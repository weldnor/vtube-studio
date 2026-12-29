"""Feeds every open output at a constant rate from its freshest received frame."""

from __future__ import annotations

import logging
import socket
import threading
import time
from collections import deque
from collections.abc import Callable
from typing import Any

import cv2
import numpy as np
from vtube_protocol import (
    PacketType,
    PixelFormat,
    ProtocolError,
    now_us,
    pack_control,
    prefer_low_latency,
    read_packet,
    summarize_ms,
    unpack_audio,
    unpack_control,
)

from . import driver
from .audio_buffer import CHANNELS, Samples
from .audio_device import AudioDevice, open_audio_device
from .audio_output import AudioChannel, AudioMode
from .sinks import HOST, Frame, Mode, OutputError, Sink, SoundSink, VirtualCamera

log = logging.getLogger("vtube.output")

# A new frame may be sent this part of a period earlier or later than planned.
PHASE_TOLERANCE = 0.3
PHASE_GAIN = 0.1
POLL_S = 0.001


def placeholder(mode: Mode) -> Frame | None:
    """Shown until the first frame arrives. Over a game nothing is better than a text, and a video
    begins with its first frame."""
    if mode.file:
        return None
    if mode.is_transparent:
        return np.zeros(mode.shape, np.uint8)
    frame = np.full(mode.shape, 32, np.uint8)
    text, font = "vtube-studio is starting", cv2.FONT_HERSHEY_SIMPLEX
    scale = mode.width / 900
    (width, height), _ = cv2.getTextSize(text, font, scale, 2)
    origin = ((mode.width - width) // 2, (mode.height + height) // 2)
    cv2.putText(frame, text, origin, font, scale, (220, 220, 220), 2, cv2.LINE_AA)
    return frame


class Channel:
    """One output of the application. Has its own thread, so outputs do not affect each other."""

    def __init__(
        self,
        output_id: str,
        create_sink: Callable[[Mode], Sink],
        reply: Callable[[dict[str, Any]], None],
    ) -> None:
        self.id = output_id
        self._create_sink = create_sink
        self._reply = reply
        self._condition = threading.Condition()
        self._stopped = False
        self._requested = False  # `_wanted` is not applied yet
        self._wanted: Mode | None = None  # None is closed
        self._mode: Mode | None = None
        self._latest: tuple[Frame, int] | None = None
        # Frames that wait for the delay of the mode: when each came, the frame and its timestamp.
        self._waiting: deque[tuple[float, Frame, int]] = deque()
        self._transfer: list[float] = []
        self._listener: SoundSink | None = None  # the open sink, when it takes sound
        self._thread = threading.Thread(target=self._run, name=f"output-{output_id}", daemon=True)
        self._thread.start()

    @property
    def is_open(self) -> bool:
        return self._wanted is not None

    def request(self, mode: Mode | None) -> None:
        """Open with this mode, or close."""
        with self._condition:
            self._wanted, self._requested = mode, True
            self._condition.notify_all()

    def submit(self, frame: Frame, timestamp_us: int, transfer_us: float) -> None:
        with self._condition:
            mode = self._wanted
            if mode is None or frame.shape != mode.shape:
                return  # a frame from before the settings changed
            self._transfer.append(transfer_us)
            self._waiting.append((time.perf_counter(), frame, timestamp_us))
            self._take_due(mode)

    def _take_due(self, mode: Mode) -> None:
        """Make the freshest frame that has waited long enough the latest one. Needs the lock."""
        came_before = time.perf_counter() - mode.delay_ms / 1000
        while self._waiting and self._waiting[0][0] <= came_before:
            _, frame, timestamp_us = self._waiting.popleft()
            self._latest = (frame, timestamp_us)

    def hear(self, samples: Samples, timestamp_us: int, sequence: int) -> None:
        listener = self._listener
        if listener is not None:
            listener.hear(samples, timestamp_us, sequence)

    def stop(self) -> None:
        with self._condition:
            self._stopped = True
            self._condition.notify_all()

    def join(self) -> None:
        self._thread.join(timeout=5)

    def _run(self) -> None:
        prefer_low_latency()
        sink: Sink | None = None
        try:
            while True:
                with self._condition:
                    self._condition.wait_for(lambda: self._stopped or self._requested)
                    if self._stopped:
                        return
                    self._requested = False
                    mode = self._wanted
                    same = sink is not None and mode == self._mode
                    if not same:
                        self._mode = mode
                        if mode is None or (
                            self._waiting and self._waiting[0][1].shape != mode.shape
                        ):
                            self._waiting.clear()
                        if self._latest and (mode is None or self._latest[0].shape != mode.shape):
                            self._latest = None
                if sink and not same:
                    self._close(sink)
                    sink = None
                    log.info("output '%s' is closed", self.id)
                if mode is None:
                    self._reply({"type": "ack", "of": "close", "output": self.id})
                    continue
                if sink is None:
                    sink = self._open(mode)
                if sink:
                    self._acknowledge(sink, mode)
                    try:
                        self._feed(sink, mode)
                    except Exception as error:
                        log.exception("output '%s' failed", self.id)
                        self._close(sink)
                        sink = None
                        self._fail(f"{_kind(mode)}_failed", f"The {_title(mode)} stopped: {error}")
        finally:
            if sink:
                self._close(sink)

    def _close(self, sink: Sink) -> None:
        self._listener = None
        try:
            sink.close()
        except Exception:
            log.exception("cannot close output '%s'", self.id)

    def _fail(self, code: str, message: str, installable: str = "") -> None:
        """Report the error and wait for the next request."""
        with self._condition:
            if not self._requested:
                self._wanted = None
        reply = {"type": "error", "code": code, "output": self.id, "message": message}
        self._reply(reply | ({"installable": installable} if installable else {}))

    def _open(self, mode: Mode) -> Sink | None:
        try:
            sink = self._create_sink(mode)
        except OutputError as error:
            log.error("%s", error)
            self._fail(f"{_kind(mode)}_unavailable", str(error), error.installable)
            return None
        except Exception as error:
            log.exception("cannot open output '%s'", self.id)
            self._fail(f"{_kind(mode)}_unavailable", f"Cannot open the {_title(mode)}: {error}")
            return None
        self._listener = sink if mode.has_sound and isinstance(sink, SoundSink) else None
        log.info("output '%s': '%s', %dx%d at %g FPS", self.id, sink.name, *_mode_tuple(mode))
        return sink

    def _acknowledge(self, sink: Sink, mode: Mode) -> None:
        self._reply(
            {
                "type": "ack",
                "of": "open",
                "output": self.id,
                "device": sink.name,
                "width": mode.width,
                "height": mode.height,
                "fps": mode.fps,
            }
        )

    def _feed(self, sink: Sink, mode: Mode) -> None:
        """Send a frame every 1/fps seconds until the settings change.

        The camera and this loop have the same rate but not the same phase. A fixed schedule
        would drop and repeat frames when they arrive around its ticks, so the schedule
        slowly follows the arrival of new frames.
        """
        frame = placeholder(mode)
        last_timestamp = -1
        was_watched: bool | None = None  # Godot may have restarted, so tell it at once
        total: list[float] = []
        sent = fresh = 0
        period = 1.0 / mode.fps
        tolerance = PHASE_TOLERANCE * period
        started = deadline = time.perf_counter()
        while True:
            time.sleep(max(0.0, deadline - tolerance - time.perf_counter()))
            while True:
                with self._condition:
                    if self._stopped or self._requested:
                        return
                    self._take_due(mode)
                    latest = self._latest
                is_new = latest is not None and latest[1] != last_timestamp
                now = time.perf_counter()
                if is_new or now >= deadline + tolerance:
                    break
                time.sleep(POLL_S)
            if latest is not None:
                frame, last_timestamp = latest
            if frame is not None:
                sink.send(frame, max(last_timestamp, 0))
            if sink.is_watched != was_watched:
                was_watched = sink.is_watched
                self._reply({"type": "watched", "output": self.id, "watched": was_watched})
            sent += 1
            if is_new:
                fresh += 1
                total.append(now_us() - last_timestamp)
                deadline += (now - deadline) * PHASE_GAIN
            if now - started >= 1.0:
                self._report(sent / (now - started), fresh / (now - started), total)
                started, sent, fresh, total = now, 0, 0, []
            # After a stall continue from now instead of catching up with a burst.
            deadline = max(deadline + period, now)

    def _report(self, sent_fps: float, fresh_fps: float, total: list[float]) -> None:
        with self._condition:
            transfer, self._transfer = self._transfer, []
        stats = {"godot_output": summarize_ms(transfer), "total": summarize_ms(total)}
        log.info(
            "stats: %s fps=%.1f new=%.1f godot->output=%s/%sms total=%s/%sms",
            self.id,
            sent_fps,
            fresh_fps,
            *stats["godot_output"].values(),
            *stats["total"].values(),
        )
        self._reply({"type": "stats", "output": self.id, "fps": round(sent_fps, 1), **stats})


class Output:
    """The TCP side: opens, closes and feeds the channels as Godot asks. Sound goes to every open
    audio output and to a recording that asked for it."""

    def __init__(
        self,
        port: int,
        create_sink: Callable[[Mode], Sink] = VirtualCamera,
        open_audio: Callable[[str], AudioDevice] = open_audio_device,
    ) -> None:
        self._create_sink = create_sink
        self._open_audio = open_audio
        self._listener = socket.create_server((HOST, port))
        self.port = int(self._listener.getsockname()[1])
        self._stopped = threading.Event()
        self._client: socket.socket | None = None
        self._send_lock = threading.Lock()  # channels reply from their own threads
        self._channels: dict[str, Channel | AudioChannel] = {}
        self._installing = threading.Lock()

    def run(self) -> None:
        """Open outputs outlive the connection: Godot may restart meanwhile."""
        server = threading.Thread(target=self._serve, name="server", daemon=True)
        server.start()
        try:
            while not self._stopped.wait(0.5):  # a timeout lets Python handle signals
                pass
        finally:
            self._listener.close()
            channels = list(self._channels.values())
            for channel in channels:
                channel.stop()
            for channel in channels:
                channel.join()

    def stop(self) -> None:
        self._stopped.set()

    def _control(self, message: dict[str, Any]) -> None:
        client = self._client
        if client:
            try:
                with self._send_lock:
                    client.sendall(pack_control(message))
            except OSError as error:
                log.info("cannot reply: %s", error)

    def _serve(self) -> None:
        log.info("listening on %s:%d", HOST, self.port)
        while True:
            try:
                client, _ = self._listener.accept()
            except OSError:
                return
            with client:
                client.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
                self._client = client
                # After a restart Godot learns which outputs still work.
                still_open = [c.id for c in self._channels.values() if c.is_open]
                self._control({"type": "hello", "role": "output", "open": still_open})
                log.info("client connected")
                try:
                    self._receive(client)
                except ProtocolError as error:
                    log.error("closing the connection: %s", error)
                except OSError as error:
                    log.info("client disconnected: %s", error)
                finally:
                    self._client = None

    def _receive(self, client: socket.socket) -> None:
        stream = client.makefile("rb", buffering=1 << 20)

        def read_exactly(size: int) -> bytes:
            data = stream.read(size)
            if len(data) < size:
                raise ConnectionError("closed by the client")
            return data

        sent: dict[str, Any] = {}
        while True:
            header, payload = read_packet(read_exactly)
            if header.type is PacketType.VIDEO:
                channels = 4 if header.format is PixelFormat.RGBA8 else 3
                if len(payload) != header.width * header.height * channels:
                    raise ProtocolError("video payload does not match its size")
                # The `sent` message right before the frame tells where it goes.
                if sent.get("frame_id") != header.frame_id:
                    continue
                pixels = np.frombuffer(payload, np.uint8)
                frame = pixels.reshape(header.height, header.width, channels)
                for output_id in sent.get("outputs", []):
                    channel = self._channels.get(output_id)
                    if isinstance(channel, Channel):
                        channel.submit(frame, header.timestamp_us, now_us() - sent["time_us"])
            elif header.type is PacketType.AUDIO:
                samples = unpack_audio(header, payload)
                if header.width != CHANNELS:
                    raise ProtocolError(f"sound has {header.width} channels, expected {CHANNELS}")
                for listener in list(self._channels.values()):
                    if isinstance(listener, AudioChannel):
                        listener.submit(samples, header.timestamp_us)
                    else:
                        listener.hear(samples, header.timestamp_us, header.frame_id)
            elif header.type is PacketType.CONTROL:
                message = unpack_control(payload)
                if message.get("type") == "sent":
                    sent = message
                elif message.get("type") in ("open", "close"):
                    self._switch(message)
                elif message.get("type") == "install_driver":
                    threading.Thread(
                        target=self._install_driver,
                        args=(message.get("output"),),
                        name="install-driver",
                        daemon=True,
                    ).start()

    def _install_driver(self, output_id: Any) -> None:
        """Tells the progress to the output that needs the driver. One installation at a time."""

        def tell(state: str, text: str = "") -> None:
            self._control({"type": "driver", "output": output_id, "state": state, "message": text})

        if not self._installing.acquire(blocking=False):
            return
        try:
            left = driver.install(lambda text: tell("installing", text))
        except driver.DriverError as error:
            log.error("%s", error)
            tell("failed", str(error))
        except Exception as error:
            log.exception("cannot install the driver")
            tell("failed", f"Cannot install the virtual camera: {error}")
        else:
            tell("installed", left)
        finally:
            self._installing.release()

    def _switch(self, message: dict[str, Any]) -> None:
        output_id = message.get("output")
        try:
            if not isinstance(output_id, str) or not output_id:
                raise ValueError("'output' must be the id of an output node")
            is_audio = message.get("kind") == "audio"
            channel = self._channels.get(output_id)
            if message["type"] == "close":
                self._close(output_id, channel)
                return
            if channel and isinstance(channel, AudioChannel) != is_audio:
                raise ValueError(f"'{output_id}' is an output of another kind")
            if is_audio:
                sound = AudioMode.from_control(message)
            else:
                mode = Mode.from_control(message)
        except ValueError as error:
            self._control(
                {
                    "type": "error",
                    "code": "bad_settings",
                    "output": output_id,
                    "message": f"Output: {error}",
                }
            )
            return
        if is_audio:
            if not isinstance(channel, AudioChannel):
                channel = AudioChannel(output_id, self._open_audio, self._control)
                self._channels[output_id] = channel
            channel.request(sound)
        else:
            if not isinstance(channel, Channel):
                channel = Channel(output_id, self._create_sink, self._control)
                self._channels[output_id] = channel
            channel.request(mode)

    def _close(self, output_id: str, channel: Channel | AudioChannel | None) -> None:
        if channel:
            channel.request(None)
        else:
            self._control({"type": "ack", "of": "close", "output": output_id})


def _mode_tuple(mode: Mode) -> tuple[int, int, float]:
    return mode.width, mode.height, mode.fps


def _title(mode: Mode) -> str:
    if mode.file:
        return "recording"
    return "browser source" if mode.is_transparent else "virtual camera"


def _kind(mode: Mode) -> str:
    return _title(mode).replace(" ", "_")
