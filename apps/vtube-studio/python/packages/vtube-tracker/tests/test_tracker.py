import socket
import threading
import time
from collections.abc import Callable, Iterator
from contextlib import contextmanager
from pathlib import Path
from typing import Any

import cv2
import numpy as np
import pytest
from vtube_protocol import (
    Header,
    PacketType,
    PixelFormat,
    pack,
    pack_control,
    pack_image,
    read_packet,
    unpack_control,
)
from vtube_tracker import analysis as analysis_module
from vtube_tracker import tracker as tracker_module
from vtube_tracker.analysis import Packets
from vtube_tracker.cameras import CameraError, CameraInfo, Frame
from vtube_tracker.tracker import Settings, Tracker


class Client:
    def __init__(self, port: int) -> None:
        self.sock = socket.create_connection(("127.0.0.1", port), timeout=10)
        self.stream = self.sock.makefile("rb")

    def send(self, **message: Any) -> None:
        self.sock.sendall(pack_control(message))

    def read(self) -> tuple[Header, bytes]:
        return read_packet(self.stream.read)

    def read_control(self, kind: str) -> dict[str, Any]:
        while True:
            header, payload = self.read()
            if header.type is PacketType.CONTROL:
                message = unpack_control(payload)
                if message["type"] == kind:
                    return message

    def headers(self, seconds: float) -> list[Header]:
        end = time.monotonic() + seconds
        result = []
        while time.monotonic() < end:
            result.append(self.read()[0])
        return result

    def close(self) -> None:
        self.stream.close()
        self.sock.close()


@contextmanager
def running(**options: Any) -> Iterator[Tracker]:
    tracker = Tracker(0, **options)
    thread = threading.Thread(target=tracker.run)
    thread.start()
    try:
        yield tracker
    finally:
        tracker.stop()
        thread.join(timeout=10)
        assert not thread.is_alive()


@pytest.fixture(scope="session")
def video(tmp_path_factory: pytest.TempPathFactory) -> str:
    path = str(tmp_path_factory.mktemp("video") / "noise.avi")
    writer = cv2.VideoWriter(path, cv2.VideoWriter.fourcc(*"MJPG"), 30, (320, 180))
    for i in range(30):
        writer.write(np.full((180, 320, 3), i * 8, np.uint8))
    writer.release()
    return path


class SlowMask:
    def process(self, frame: Frame, frame_id: int, timestamp_us: int) -> Packets:
        time.sleep(0.05)
        packet = pack_image(PacketType.MASK, frame_id, timestamp_us, 1, 1, b"\xff")
        return {PacketType.MASK: packet}

    def close(self) -> None:
        pass


FAKE: dict[str, Callable[[Callable[[], Settings]], Any]] = {"mask": lambda settings: SlowMask()}


@pytest.mark.usefixtures("precise_timers")
def test_slow_model_does_not_slow_the_video(video: str) -> None:
    with running(video=video, analyzers=FAKE) as tracker:
        client = Client(tracker.server.port)
        client.send(type="configure", fps=30, analyses=["mask"])
        assert client.read_control("ack")["camera"]["width"] == 320
        headers = client.headers(2.0)
        client.close()
    videos = [h.frame_id for h in headers if h.type is PacketType.VIDEO]
    masks = [h.frame_id for h in headers if h.type is PacketType.MASK]
    assert 54 <= len(videos) <= 66
    assert 20 <= len(masks) <= 42
    assert masks == sorted(set(masks))
    assert set(masks) <= set(range(videos[-1] + 1))


def test_only_requested_analyses_run(head_video: Path) -> None:
    with running(video=str(head_video)) as tracker:
        client = Client(tracker.server.port)
        client.send(type="configure", analyses=["mask"])
        client.read_control("ack")
        types = {h.type for h in client.headers(2.0)}
        assert types - {PacketType.CONTROL} == {PacketType.VIDEO, PacketType.MASK}
        # Settings can be changed on the same connection.
        client.send(type="configure", analyses=["pose"])
        client.read_control("ack")
        client.headers(1.0)
        types = {h.type for h in client.headers(1.0)}
        assert types - {PacketType.CONTROL} == {PacketType.VIDEO, PacketType.POSE}
        # The same model gives the expression, but only when somebody asks.
        client.send(type="configure", analyses=["expression"])
        client.read_control("ack")
        client.headers(1.0)
        types = {h.type for h in client.headers(1.0)}
        assert types - {PacketType.CONTROL} == {
            PacketType.VIDEO,
            PacketType.POSE,
            PacketType.EXPRESSION,
        }
        client.close()


def test_busy_camera_is_reported_and_retried(monkeypatch: pytest.MonkeyPatch, video: str) -> None:
    attempts = []

    def open_camera(request: object) -> object:
        attempts.append(request)
        if len(attempts) < 2:
            raise CameraError("Cannot open camera 'Test'.")
        return tracker_module.open_video(video)

    monkeypatch.setattr(tracker_module, "open_camera", open_camera)
    with running(analyzers=FAKE) as tracker:
        client = Client(tracker.server.port)
        client.send(type="configure", camera=0)
        assert client.read_control("error")["message"] == "Cannot open camera 'Test'."
        client.read_control("ack")
        client.close()


def test_same_camera_stays_open(monkeypatch: pytest.MonkeyPatch, video: str) -> None:
    opened = []
    analyzers = []

    def open_camera(request: object) -> object:
        opened.append(tracker_module.open_video(video))
        return opened[-1]

    def create(settings: Callable[[], Settings]) -> SlowMask:
        analyzers.append(settings)
        return SlowMask()

    monkeypatch.setattr(tracker_module, "open_camera", open_camera)
    with running(analyzers={"mask": create}) as tracker:
        client = Client(tracker.server.port)
        client.send(type="configure", camera=0, analyses=["mask"])
        client.read_control("ack")
        client.headers(0.3)
        client.send(type="configure", camera=0, analyses=["mask"], pose_smoothing=0.9)
        client.read_control("ack")
        client.headers(0.2)
        assert len(opened) == len(analyzers) == 1
        assert analyzers[0]().pose_smoothing == 0.9  # the running analyzer sees the new value

        client.send(type="configure", camera=0, analyses=[])
        client.read_control("ack")
        client.headers(0.2)  # the last mask may still be on its way
        assert PacketType.MASK not in {h.type for h in client.headers(0.3)}
        assert len(opened) == 1

        client.send(type="configure", camera=1)
        client.read_control("ack")
        assert len(opened) == 2
        assert not opened[0]._capture.isOpened()

        client.send(type="close")
        deadline = time.monotonic() + 3
        while opened[1]._capture.isOpened() and time.monotonic() < deadline:
            time.sleep(0.02)
        assert not opened[1]._capture.isOpened()
        client.close()


@pytest.mark.parametrize("fails_at", ["start", "work"])
def test_failed_analysis_is_reported_and_restarted(
    monkeypatch: pytest.MonkeyPatch, video: str, fails_at: str
) -> None:
    monkeypatch.setattr(analysis_module, "RETRY_S", 0.2)
    created = []

    class Broken(SlowMask):
        def process(self, frame: Frame, frame_id: int, timestamp_us: int) -> Packets:
            raise RuntimeError("no model")

    def create(settings: Callable[[], Settings]) -> SlowMask:
        created.append(settings)
        if len(created) > 2:
            return SlowMask()
        if fails_at == "start":
            raise RuntimeError("no model")
        return Broken()

    with running(video=video, analyzers={"mask": create}) as tracker:
        client = Client(tracker.server.port)
        client.send(type="configure", analyses=["mask"])
        messages = []
        while not messages or messages[-1].get("of") != "analysis":
            header, payload = client.read()
            assert header.type is not PacketType.MASK
            if header.type is PacketType.CONTROL:
                messages.append(unpack_control(payload))
        errors = [m for m in messages if m["type"] == "error"]
        assert len(errors) == 1  # the same error is not repeated
        assert (errors[0]["code"], errors[0]["analysis"]) == ("analysis_failed", "mask")
        assert "no model" in errors[0]["message"]
        assert PacketType.MASK in {h.type for h in client.headers(0.5)}
        client.close()
    assert len(created) == 3


def test_cameras_are_listed(monkeypatch: pytest.MonkeyPatch) -> None:
    cameras = [CameraInfo(0, "Front"), CameraInfo(2, "Desk")]
    monkeypatch.setattr(tracker_module, "list_cameras", lambda: cameras)
    with running() as tracker:
        client = Client(tracker.server.port)
        client.send(type="list_cameras")
        assert client.read_control("cameras")["cameras"] == [
            {"index": 0, "name": "Front"},
            {"index": 2, "name": "Desk"},
        ]
        client.close()


def test_bad_settings_are_reported() -> None:
    with running() as tracker:
        client = Client(tracker.server.port)
        client.send(type="configure", analyses=["smile"])
        assert "unknown analyses: smile" in client.read_control("error")["message"]
        client.close()


def test_other_major_version_is_disconnected() -> None:
    with running() as tracker:
        client = Client(tracker.server.port)
        assert client.read_control("hello")["role"] == "tracker"
        header = Header(PacketType.CONTROL, PixelFormat.JSON, 0, 0, 0, 0, 2, version=0x0200)
        client.sock.sendall(pack(header, b"{}"))
        assert client.stream.read(1) == b""
        client.close()


def test_new_client_gets_fresh_frames_after_a_pause(video: str) -> None:
    with running(video=video) as tracker:
        client = Client(tracker.server.port)
        client.send(type="configure", fps=30)
        client.read_control("ack")
        client.close()
        client = Client(tracker.server.port)
        client.send(type="configure", fps=30)
        client.read_control("ack")
        assert client.headers(0.2)
        client.close()


def test_listens_on_loopback_only() -> None:
    with running() as tracker:
        assert tracker.server._listener.getsockname()[0] == "127.0.0.1"


def test_mask_quality_is_checked() -> None:
    assert Settings.from_control({}).mask_quality == "fast"
    assert Settings.from_control({"mask_quality": "accurate"}).mask_quality == "accurate"
    with pytest.raises(ValueError, match="mask_quality"):
        Settings.from_control({"mask_quality": "best"})
