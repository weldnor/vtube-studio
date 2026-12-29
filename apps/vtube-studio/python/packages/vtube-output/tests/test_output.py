import hashlib
import socket
import threading
import time
from collections.abc import Callable, Iterator
from pathlib import Path
from typing import Any

import numpy as np
import pytest
from vtube_output import driver
from vtube_output.environment import find_problem, instructions
from vtube_output.output import Output, placeholder
from vtube_output.sinks import Frame, Mode, OutputError
from vtube_protocol import (
    PacketType,
    now_us,
    pack_control,
    pack_image,
    pack_sent,
    read_packet,
    unpack_control,
)

MODE = Mode(64, 36, 30)


class FakeSink:
    name = "fake"
    is_watched = True

    def __init__(self, mode: Mode) -> None:
        self.mode = mode
        self.frames: list[tuple[float, int]] = []
        self.closed = False

    def send(self, frame: Frame, timestamp_us: int = 0) -> None:
        self.frames.append((time.perf_counter(), int(frame[0, 0, 0])))

    def close(self) -> None:
        self.closed = True


class Running:
    def __init__(self) -> None:
        self.sinks: list[FakeSink] = []
        self.output = Output(0, self._create)
        self.thread = threading.Thread(target=self.output.run)
        self.thread.start()

    def _create(self, mode: Mode) -> FakeSink:
        self.sinks.append(FakeSink(mode))
        return self.sinks[-1]


class Client:
    def __init__(self, port: int) -> None:
        self.sock = socket.create_connection(("127.0.0.1", port), timeout=5)
        self.stream = self.sock.makefile("rb")

    def open(self, mode: Mode = MODE, output: str = "out") -> None:
        size: dict[str, Any] = {"width": mode.width, "height": mode.height, "fps": mode.fps}
        if mode.device:
            size["device"] = mode.device
        self.sock.sendall(pack_control({"type": "open", "output": output, **size}))

    def close_output(self, output: str = "out") -> None:
        self.sock.sendall(pack_control({"type": "close", "output": output}))

    def send(self, frame_id: int, value: int, mode: Mode = MODE, output: str = "out") -> None:
        payload = bytes([value]) * (mode.width * mode.height * 3)
        video = pack_image(
            PacketType.VIDEO, frame_id, now_us() - 5000, mode.width, mode.height, payload
        )
        self.sock.sendall(pack_sent(frame_id, outputs=[output]) + video)

    def expect(self, kind: str) -> dict[str, Any]:
        while True:
            message = unpack_control(read_packet(self.stream.read)[1])
            if message["type"] == kind:
                return message

    def close(self) -> None:
        self.stream.close()
        self.sock.close()


@pytest.fixture
def running() -> Iterator[Running]:
    running = Running()
    yield running
    running.output.stop()
    running.thread.join(timeout=5)
    assert not running.thread.is_alive()
    assert all(sink.closed for sink in running.sinks)


@pytest.mark.usefixtures("precise_timers")
def test_constant_rate_and_repeated_frame_after_godot_crash(running: Running) -> None:
    client = Client(running.output.port)
    assert client.expect("hello")["role"] == "output"
    client.open()
    assert client.expect("ack")["device"] == "fake"
    time.sleep(0.2)
    sink = running.sinks[0]
    assert {value for _, value in sink.frames} == {32}  # the placeholder
    client.send(1, 200)
    time.sleep(0.2)
    client.close()  # Godot crashed
    time.sleep(1.0)
    assert sink.frames[-1][1] == 200
    client = Client(running.output.port)
    assert client.expect("hello")["open"] == ["out"]
    client.open()
    client.expect("ack")
    assert len(running.sinks) == 1  # the camera was not reopened
    assert not sink.closed
    assert sink.frames[-1][1] == 200
    times = [t for t, _ in sink.frames]
    assert len(times) / (times[-1] - times[0]) == pytest.approx(30, abs=3)
    assert max(np.diff(times)) < 0.15
    client.close()


def test_outputs_are_switched_independently(running: Running) -> None:
    client = Client(running.output.port)
    assert client.expect("hello")["open"] == []
    time.sleep(0.1)
    assert not running.sinks  # nothing is opened without a command
    client.open(output="a")
    assert client.expect("ack")["output"] == "a"
    client.open(output="b")
    assert client.expect("ack")["output"] == "b"
    a, b = running.sinks
    client.send(1, 50, output="a")
    client.send(1, 60, output="b")
    client.send(2, 70, output="nobody")
    time.sleep(0.3)
    assert (a.frames[-1][1], b.frames[-1][1]) == (50, 60)

    client.close_output("a")
    answer = client.expect("ack")
    assert (answer["of"], answer["output"]) == ("close", "a")
    assert a.closed
    assert not b.closed
    client.send(3, 51, output="a")
    client.send(3, 61, output="b")
    time.sleep(0.3)
    assert a.frames[-1][1] == 50
    assert b.frames[-1][1] == 61

    client.open(output="a")
    assert client.expect("ack")["of"] == "open"
    assert len(running.sinks) == 3
    client.close()


def test_changed_mode_reopens_the_camera(running: Running) -> None:
    client = Client(running.output.port)
    client.open()
    client.expect("ack")
    client.open(Mode(32, 18, 60))
    assert client.expect("ack")["width"] == 32
    assert running.sinks[0].closed
    client.send(1, 99)  # the old size is ignored
    client.send(2, 7, Mode(32, 18, 60))
    time.sleep(0.2)
    assert {value for _, value in running.sinks[1].frames} <= {32, 7}
    assert running.sinks[1].frames[-1][1] == 7
    client.close()


def test_other_device_reopens_the_camera(running: Running) -> None:
    client = Client(running.output.port)
    client.open()
    client.expect("ack")
    assert running.sinks[0].mode.device == ""
    client.open(Mode(64, 36, 30, "Unity Video Capture"))
    client.expect("ack")
    assert running.sinks[0].closed
    assert running.sinks[1].mode.device == "Unity Video Capture"
    client.close()


def test_device_must_be_text() -> None:
    with pytest.raises(ValueError, match="device"):
        Mode.from_control({"width": 64, "height": 36, "fps": 30, "device": 3})
    assert Mode.from_control({"width": 64, "height": 36, "fps": 30}).device == ""


@pytest.mark.usefixtures("precise_timers")
@pytest.mark.parametrize("source_fps", [29.5, 30.5])
def test_frames_are_not_lost_at_the_same_rate(running: Running, source_fps: float) -> None:
    """The phase of the source drifts through a whole period of the output."""
    client = Client(running.output.port)
    client.open()
    client.expect("ack")
    count, started = 75, time.perf_counter()
    for i in range(count):
        client.send(i, i + 100)
        jitter = 0.004 * (i % 3)
        time.sleep(max(0.0, started + (i + 1) / source_fps + jitter - time.perf_counter()))
    values = {value for _, value in running.sinks[0].frames} - {32}
    assert len(values) >= count - 5
    client.close()


@pytest.mark.usefixtures("precise_timers")
def test_faster_source_does_not_speed_up_the_output(running: Running) -> None:
    client = Client(running.output.port)
    client.open()
    client.expect("ack")
    for i in range(120):
        client.send(i, i + 100)
        time.sleep(1 / 60)
    times = [t for t, _ in running.sinks[0].frames]
    assert len(times) / (times[-1] - times[0]) == pytest.approx(30, abs=2)
    client.close()


def test_stats_are_reported(running: Running) -> None:
    client = Client(running.output.port)
    client.open()
    client.expect("ack")
    for i in range(20):
        client.send(i, i)
        time.sleep(0.02)
    stats = client.expect("stats")
    assert 5 <= stats["total"]["mean"] < 60
    assert 0 <= stats["godot_output"]["mean"] < stats["total"]["mean"]
    client.close()


def test_missing_driver_is_reported() -> None:
    def fail(mode: Mode) -> FakeSink:
        raise OutputError(instructions("win32"))

    output = Output(0, fail)
    thread = threading.Thread(target=output.run)
    thread.start()
    client = Client(output.port)
    for _ in range(2):  # the user may try again
        client.open()
        error = client.expect("error")
        assert "Install OBS Studio" in error["message"]
        assert error["output"] == "out"
    client.close()
    output.stop()
    thread.join(timeout=5)


def test_broken_camera_is_reported_and_can_be_reopened(running: Running) -> None:
    client = Client(running.output.port)
    client.open()
    client.expect("ack")

    def fail(frame: Frame, timestamp_us: int = 0) -> None:
        raise RuntimeError("device lost")

    running.sinks[0].send = fail  # type: ignore[method-assign]
    error = client.expect("error")
    assert (error["code"], error["output"]) == ("virtual_camera_failed", "out")
    assert "device lost" in error["message"]
    assert running.sinks[0].closed
    client.close()

    client = Client(running.output.port)
    assert client.expect("hello")["open"] == []
    client.open()
    assert client.expect("ack")["of"] == "open"
    client.send(1, 80)
    time.sleep(0.2)
    assert running.sinks[1].frames[-1][1] == 80
    client.close()


def test_unexpected_error_while_opening_is_reported() -> None:
    def fail(mode: Mode) -> FakeSink:
        raise ValueError("bad mode")

    output = Output(0, fail)
    thread = threading.Thread(target=output.run)
    thread.start()
    client = Client(output.port)
    for _ in range(2):
        client.open()
        assert "bad mode" in client.expect("error")["message"]
    client.close()
    output.stop()
    thread.join(timeout=5)


def test_placeholder_has_text() -> None:
    frame = placeholder(Mode(1280, 720, 30))
    assert frame.shape == (720, 1280, 3)
    assert frame.max() > 200


def test_linux_environment(tmp_path: Path) -> None:
    assert "modprobe v4l2loopback" in (find_problem("linux", tmp_path) or "")
    caps = tmp_path / "sys/module/v4l2loopback/parameters/exclusive_caps"
    caps.parent.mkdir(parents=True)
    caps.write_text("N,N,N\n")
    assert "exclusive_caps=1" in (find_problem("linux", tmp_path) or "")
    caps.write_text("Y,N,N\n")
    assert find_problem("linux", tmp_path) is None


def test_every_os_has_instructions() -> None:
    assert "OBS Studio 30" in instructions("darwin")
    assert "OBS Studio" in instructions("win32")
    assert "exclusive_caps=1" in instructions("linux")


@pytest.mark.usefixtures("precise_timers")
def test_delayed_frames_come_later_and_in_order(running: Running) -> None:
    client = Client(running.output.port)
    settings = {"type": "open", "output": "out", "width": 64, "height": 36, "fps": 30}

    def open_with(delay: float) -> None:
        client.sock.sendall(pack_control({**settings, "delay_ms": delay}))
        client.expect("ack")

    open_with(130)
    sent: dict[int, float] = {}
    for value in range(100, 130):
        sent[value] = time.perf_counter()
        client.send(value, value)
        time.sleep(1 / 30)
    time.sleep(0.3)
    sink = running.sinks[0]
    values = [value for _, value in sink.frames if value >= 100]
    assert values == sorted(values)
    assert values[-1] == 129
    first: dict[int, float] = {}
    for at, value in sink.frames:
        first.setdefault(value, at)
    waited = [first[value] - at for value, at in sent.items() if value in first]
    assert len(waited) >= 25  # the rest fell between two ticks, as without the delay
    assert min(waited) >= 0.129
    assert np.median(waited) == pytest.approx(0.13, abs=0.035)

    open_with(0)
    client.send(200, 200)
    time.sleep(0.1)
    assert sink.frames[-1][1] == 200
    assert len(running.sinks) == 1  # another delay does not open the camera again
    client.close()


@pytest.mark.parametrize("delay", [-1, 1001, "130", True])
def test_bad_delay(delay: object) -> None:
    with pytest.raises(ValueError, match="delay_ms"):
        Mode.from_control({"width": 64, "height": 36, "fps": 30, "delay_ms": delay})


def install_with(
    monkeypatch: pytest.MonkeyPatch, install: Callable[[Callable[[str], None]], str]
) -> list[dict[str, Any]]:
    """The replies to a request for the driver, up to the last one."""
    monkeypatch.setattr(driver, "install", install)
    output = Output(0, FakeSink)
    thread = threading.Thread(target=output.run)
    thread.start()
    client = Client(output.port)
    client.sock.sendall(pack_control({"type": "install_driver", "output": "out"}))
    replies = [client.expect("driver")]
    while replies[-1]["state"] == "installing":
        replies.append(client.expect("driver"))
    client.close()
    output.stop()
    thread.join(timeout=5)
    return replies


def test_driver_is_installed_on_request(monkeypatch: pytest.MonkeyPatch) -> None:
    def install(progress: Callable[[str], None]) -> str:
        progress("50%")
        return ""

    replies = install_with(monkeypatch, install)
    assert [(r["state"], r["message"]) for r in replies] == [
        ("installing", "50%"),
        ("installed", ""),
    ]
    assert replies[0]["output"] == "out"


def test_failed_installation_is_reported(monkeypatch: pytest.MonkeyPatch) -> None:
    def install(progress: Callable[[str], None]) -> str:
        raise driver.DriverError("cancelled")

    assert install_with(monkeypatch, install)[-1]["message"] == "cancelled"


def test_missing_driver_tells_what_can_be_installed() -> None:
    def fail(mode: Mode) -> FakeSink:
        raise OutputError("no driver", "OBS Studio")

    output = Output(0, fail)
    thread = threading.Thread(target=output.run)
    thread.start()
    client = Client(output.port)
    client.open()
    assert client.expect("error")["installable"] == "OBS Studio"
    client.close()
    output.stop()
    thread.join(timeout=5)


def test_download_is_checked(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    (tmp_path / "file").write_bytes(b"driver")
    monkeypatch.setattr(driver, "OBS_URL", tmp_path.as_uri())
    target = tmp_path / "target"
    target.mkdir()
    shown: list[str] = []
    good = driver.Download("file", hashlib.sha256(b"driver").hexdigest())
    assert driver.fetch(good, target, shown.append).read_bytes() == b"driver"
    assert shown[-1].endswith("100%")
    with pytest.raises(driver.DriverError, match="checksum"):
        driver.fetch(driver.Download("file", "0" * 64), target, shown.append)
