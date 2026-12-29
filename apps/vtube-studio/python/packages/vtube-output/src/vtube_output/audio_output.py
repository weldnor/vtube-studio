"""The virtual microphone as an output of the application."""

from __future__ import annotations

import logging
import math
import threading
from collections.abc import Callable
from dataclasses import dataclass
from typing import Any

from vtube_protocol import now_us, prefer_low_latency, summarize_ms

from .audio_buffer import MAX_DELAY_S, JitterBuffer, Samples
from .audio_device import AudioDevice
from .sinks import OutputError

log = logging.getLogger("vtube.output")

KIND = "virtual_microphone"
STATS_S = 1.0


@dataclass(frozen=True, slots=True)
class AudioMode:
    device: str = ""
    delay_ms: float = 0.0

    @classmethod
    def from_control(cls, message: dict[str, Any]) -> AudioMode:
        device = message.get("device", "")
        if not isinstance(device, str):
            raise ValueError("'device' must be the name of an audio device")  # noqa: TRY004
        delay = message.get("delay_ms", 0)
        if isinstance(delay, bool) or not isinstance(delay, int | float):
            raise ValueError("'delay_ms' must be a number")  # noqa: TRY004
        if not math.isfinite(delay) or not 0 <= delay <= MAX_DELAY_S * 1000:
            raise ValueError(f"'delay_ms' must be from 0 to {MAX_DELAY_S * 1000:g}")
        return cls(device, float(delay))


class AudioChannel:
    """Has its own thread, so opening a slow device does not stop the picture."""

    def __init__(
        self,
        output_id: str,
        open_device: Callable[[str], AudioDevice],
        reply: Callable[[dict[str, Any]], None],
    ) -> None:
        self.id = output_id
        self._open_device = open_device
        self._reply = reply
        self._condition = threading.Condition()
        self._stopped = False
        self._requested = False
        self._wanted: AudioMode | None = None
        self._buffer: JitterBuffer | None = None
        self._latencies: list[float] = []
        self._thread = threading.Thread(target=self._run, name=f"output-{output_id}", daemon=True)
        self._thread.start()

    @property
    def is_open(self) -> bool:
        return self._wanted is not None

    def request(self, mode: AudioMode | None) -> None:
        """Open, change the delay, or close."""
        with self._condition:
            self._wanted, self._requested = mode, True
            self._condition.notify_all()

    def submit(self, samples: Samples, timestamp_us: int) -> None:
        buffer = self._buffer
        if buffer is not None:
            buffer.write(samples, timestamp_us)

    def stop(self) -> None:
        with self._condition:
            self._stopped = True
            self._condition.notify_all()

    def join(self) -> None:
        self._thread.join(timeout=10)

    def _run(self) -> None:
        device: AudioDevice | None = None
        opened: AudioMode | None = None
        try:
            while True:
                with self._condition:
                    self._condition.wait_for(
                        lambda: self._stopped or self._requested, STATS_S if device else None
                    )
                    if self._stopped:
                        return
                    requested, self._requested = self._requested, False
                    mode = self._wanted
                if not requested:
                    if device and device.error:
                        text = device.error
                        self._close(device)
                        device = None
                        self._fail("failed", f"The virtual microphone stopped: {text}")
                    elif device:
                        self._report()
                    continue
                if device and (mode is None or opened is None or mode.device != opened.device):
                    self._close(device)
                    device = None
                if mode is None:
                    self._reply({"type": "ack", "of": "close", "output": self.id})
                    continue
                if device and self._buffer:
                    self._buffer.set_delay(mode.delay_ms / 1000)
                else:
                    device = self._open(mode)
                opened = mode
                if device:
                    self._reply(
                        {"type": "ack", "of": "open", "output": self.id, "device": device.name}
                    )
        finally:
            if device:
                self._close(device)

    def _open(self, mode: AudioMode) -> AudioDevice | None:
        device: AudioDevice | None = None
        try:
            device = self._open_device(mode.device)
            self._buffer = JitterBuffer(mode.delay_ms / 1000)
            device.start(self._pull_from(self._buffer, device))
        except Exception as error:
            if device:
                self._close(device)
            self._buffer = None
            if isinstance(error, OutputError):
                log.error("%s", error)
                text = str(error)
            else:
                log.exception("cannot open output '%s'", self.id)
                text = f"Cannot open the virtual microphone: {error}"
            self._fail("unavailable", text)
            return None
        log.info("output '%s': '%s'", self.id, device.name)
        return device

    def _pull_from(self, buffer: JitterBuffer, device: AudioDevice) -> Callable[[int], Samples]:
        is_first = True

        def pull(count: int) -> Samples:
            nonlocal is_first
            if is_first:
                is_first = False
                prefer_low_latency()  # for the thread of the device
            samples, time_us = buffer.read(count)
            if time_us is not None:
                self._latencies.append(now_us() - time_us + device.latency_s * 1e6)
            return samples

        return pull

    def _close(self, device: AudioDevice) -> None:
        self._buffer = None
        try:
            device.close()
        except Exception:
            log.exception("cannot close output '%s'", self.id)
        log.info("output '%s' is closed", self.id)

    def _fail(self, what: str, message: str) -> None:
        """Report the error and wait for the next request."""
        with self._condition:
            if not self._requested:
                self._wanted = None
        self._reply(
            {"type": "error", "code": f"{KIND}_{what}", "output": self.id, "message": message}
        )

    def _report(self) -> None:
        buffer, mode = self._buffer, self._wanted
        if buffer is None or mode is None:
            return
        latencies, self._latencies = self._latencies, []
        # The delay is what the user asked for, not what the way of the sound costs.
        audio = summarize_ms([max(0.0, value - mode.delay_ms * 1000) for value in latencies])
        self._reply(
            {
                "type": "stats",
                "output": self.id,
                "kind": "audio",
                "audio_ms": audio,
                "buffer_ms": round(buffer.level_ms, 1),
                "underruns": buffer.underruns,
            }
        )
