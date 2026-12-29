import socket
import subprocess
import threading
import time
from collections.abc import Iterator
from typing import Any

import numpy as np
import pytest
from vtube_output import audio_linux
from vtube_output.audio_buffer import BLOCK, RATE, Samples
from vtube_output.audio_device import (
    INSTALLATION,
    INSTRUCTIONS,
    NullAudioDevice,
    Pull,
    find_cable,
)
from vtube_output.audio_linux import LinuxDevice, PipeWire, PulseAudio, stale_modules
from vtube_output.audio_output import AudioMode
from vtube_output.output import Output
from vtube_output.sinks import NullSink, OutputError
from vtube_protocol import (
    now_us,
    pack_audio,
    pack_control,
    read_packet,
    unpack_control,
)

ID = "virtual_microphone"


class FakeDevice:
    name = "fake microphone"
    latency_s = 0.005

    def __init__(self) -> None:
        self.error = ""
        self.closed = False
        self.played: list[Samples] = []
        self._thread = threading.Thread(target=self._run, daemon=True)

    def start(self, pull: Pull) -> None:
        self.pull = pull
        self._thread.start()

    def _run(self) -> None:
        planned = time.perf_counter()
        while not self.closed:
            self.played.append(self.pull(BLOCK))
            planned += BLOCK / RATE
            time.sleep(max(0.0, planned - time.perf_counter()))

    def close(self) -> None:
        self.closed = True


class Running:
    def __init__(self) -> None:
        self.devices: list[FakeDevice] = []
        self.problem = ""
        self.output = Output(0, NullSink, self._open)
        self.thread = threading.Thread(target=self.output.run)
        self.thread.start()
        self.sock = socket.create_connection(("127.0.0.1", self.output.port), timeout=5)
        self.stream = self.sock.makefile("rb")

    def _open(self, wanted: str) -> FakeDevice:
        if self.problem:
            raise OutputError(self.problem)
        self.devices.append(FakeDevice())
        return self.devices[-1]

    def open(self, **settings: Any) -> None:
        self.send({"type": "open", "output": ID, "kind": "audio", **settings})

    def send(self, message: dict[str, Any]) -> None:
        self.sock.sendall(pack_control(message))

    def expect(self, kind: str, output: str = ID) -> dict[str, Any]:
        while True:
            message = unpack_control(read_packet(self.stream.read)[1])
            if message["type"] == kind and message.get("output", output) == output:
                return message

    def close(self) -> None:
        self.stream.close()
        self.sock.close()
        self.output.stop()
        self.thread.join(timeout=5)
        assert not self.thread.is_alive()
        assert all(device.closed for device in self.devices)


@pytest.fixture
def running() -> Iterator[Running]:
    running = Running()
    yield running
    running.close()


@pytest.mark.usefixtures("precise_timers")
def test_sound_reaches_the_device(running: Running) -> None:
    running.open(delay_ms=50)
    assert running.expect("ack")["device"] == "fake microphone"
    block = np.full((BLOCK, 2), 0.25, np.float32)
    started = time.perf_counter()
    for i in range(150):
        running.sock.sendall(pack_audio(i, now_us() - 10_000, block))
        time.sleep(max(0.0, started + (i + 1) * 0.01 - time.perf_counter()))
    running.expect("stats")
    stats = running.expect("stats") if running.devices[0].played else {}
    assert stats["kind"] == "audio"
    # 10 ms of the block, about 30 ms of the buffer and 5 ms of the device, without the delay.
    assert 20 < stats["audio_ms"]["mean"] < 80
    sound = np.concatenate(running.devices[0].played)
    assert sound.max() == pytest.approx(0.25)


def test_delay_changes_without_reopening(running: Running) -> None:
    running.open(delay_ms=0)
    running.expect("ack")
    running.open(delay_ms=120)
    running.expect("ack")
    assert len(running.devices) == 1
    running.open(delay_ms=120, device="Another cable")
    running.expect("ack")
    assert len(running.devices) == 2
    assert running.devices[0].closed
    running.send({"type": "close", "output": ID})
    assert running.expect("ack")["of"] == "close"
    assert running.devices[1].closed


def test_missing_device_does_not_stop_the_picture(running: Running) -> None:
    running.send({"type": "open", "output": "camera", "width": 64, "height": 36, "fps": 30})
    running.expect("ack", "camera")
    running.problem = INSTRUCTIONS["darwin"]
    running.open()
    error = running.expect("error")
    assert error["code"] == "virtual_microphone_unavailable"
    assert "BlackHole 2ch" in error["message"]
    assert INSTALLATION in error["message"]
    running.expect("stats", "camera")
    running.problem = ""
    running.open()  # after the installation
    running.expect("ack")


def test_lost_device_is_reported(running: Running) -> None:
    running.open()
    running.expect("ack")
    running.devices[0].error = "unplugged"
    error = running.expect("error")
    assert error["code"] == "virtual_microphone_failed"
    assert "unplugged" in error["message"]
    assert running.devices[0].closed


@pytest.mark.parametrize("settings", [{"delay_ms": -1}, {"delay_ms": "5"}, {"delay_ms": 1e9}])
def test_bad_settings(running: Running, settings: dict[str, Any]) -> None:
    running.open(**settings)
    assert running.expect("error")["code"] == "bad_settings"
    assert not running.devices


def test_device_must_be_text() -> None:
    with pytest.raises(ValueError, match="device"):
        AudioMode.from_control({"device": 3})


def test_null_device_takes_the_sound() -> None:
    device, counts = NullAudioDevice(), []

    def pull(count: int) -> Samples:
        counts.append(count)
        return np.zeros((count, 2), np.float32)

    device.start(pull)
    time.sleep(0.3)
    device.close()
    assert 0.1 * RATE < sum(counts) < 0.5 * RATE


APIS = ["MME", "Windows DirectSound", "Windows WASAPI", "Windows WDM-KS"]


def listed(name: str, api: int, outputs: int = 2) -> dict[str, Any]:
    return {"name": name, "hostapi": api, "max_output_channels": outputs}


def test_finds_vb_cable() -> None:
    devices = [
        listed("Speakers (Realtek)", 2),
        listed("CABLE Input (VB-Audio Virtual C", 0),
        listed("CABLE Output (VB-Audio Virtual Cable)", 2, 0),
        listed("CABLE Input (VB-Audio Virtual Cable)", 3),
        listed("CABLE Input (VB-Audio Virtual Cable)", 2),
    ]
    found = find_cable(devices, APIS, "win32")
    assert found is not None
    assert (found.number, found.api, found.microphone) == (4, "Windows WASAPI", "CABLE Output")
    assert find_cable(devices[:1], APIS, "win32") is None
    other = find_cable([listed("CABLE-B Input (VB-Audio Cable B)", 1)], APIS, "win32")
    assert other is not None
    assert other.microphone == "CABLE-B Output"
    chosen = find_cable(devices, APIS, "win32", "realtek")
    assert chosen is not None
    assert chosen.number == 0


def test_finds_blackhole() -> None:
    devices = [listed("MacBook Speakers", 0), listed("BlackHole 16ch", 0, 16)]
    apis = ["Core Audio"]
    found = find_cable([*devices, listed("BlackHole 2ch", 0)], apis, "darwin")
    assert found is not None
    assert (found.number, found.microphone) == (2, "BlackHole 2ch")
    assert find_cable(devices[:1], apis, "darwin") is None


class FakeTools:
    """The tools of the sound server and the processes that are started."""

    def __init__(self, monkeypatch: pytest.MonkeyPatch) -> None:
        self.log: list[str] = []
        self.failing = ""
        monkeypatch.setattr(audio_linux, "run", self.run)
        monkeypatch.setattr(audio_linux, "spawn", self.spawn)
        monkeypatch.setattr(audio_linux, "end", self.end)

    def run(self, *command: str) -> str:
        line = " ".join(command)
        self.log.append(line)
        if self.failing and self.failing in line:
            raise subprocess.CalledProcessError(1, command, stderr="Failure: No such entity")
        if command[:2] == ("pw-cli", "ls"):
            return 'node.name = "sink-1"\nnode.name = "vtube-studio-microphone"'
        return "42\n" if "module-null-sink" in line else "43\n"

    def spawn(self, command: list[str], has_input: bool) -> Any:
        self.log.append(command[0])
        return FakeProcess(command[0])

    def end(self, process: Any) -> None:
        if process:
            self.log.append(f"end {process.name}")


class FakeProcess:
    def __init__(self, name: str) -> None:
        self.name = name

    def poll(self) -> None:
        return None


def test_pulse_modules_are_removed(monkeypatch: pytest.MonkeyPatch) -> None:
    tools = FakeTools(monkeypatch)
    device = LinuxDevice(PulseAudio("sink-1"))
    assert device.name == "vtube-studio microphone"
    assert "sink_name=sink-1" in tools.log[0]
    assert "master=sink-1.monitor" in tools.log[1]
    device.close()
    assert tools.log[2:] == ["pactl unload-module 43", "pactl unload-module 42"]


def test_a_half_made_device_is_removed(monkeypatch: pytest.MonkeyPatch) -> None:
    tools = FakeTools(monkeypatch)
    tools.failing = "module-remap-source"
    with pytest.raises(OutputError, match="No such entity"):
        LinuxDevice(PulseAudio("sink-1"))
    assert tools.log[-1] == "pactl unload-module 42"


def test_pipewire_device_ends_with_its_process(monkeypatch: pytest.MonkeyPatch) -> None:
    tools = FakeTools(monkeypatch)
    device = LinuxDevice(PipeWire("sink-1"))
    device.close()
    assert tools.log == ["pw-loopback", "pw-cli ls Node", "end pw-loopback"]


def test_only_modules_of_dead_processes_are_stale() -> None:
    listing = (
        "1\tmodule-native-protocol-unix\t\n"
        "7\tmodule-null-sink\tsink_name=vtube-studio-voice-100 rate=48000\t\n"
        "8\tmodule-remap-source\tmaster=vtube-studio-voice-100.monitor\t\n"
        "9\tmodule-null-sink\tsink_name=vtube-studio-voice-200 rate=48000\t\n"
    )
    assert stale_modules(listing, lambda pid: pid == 200) == ["8", "7"]


def test_missing_tools_are_named(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(audio_linux.shutil, "which", lambda _tool: None)
    with pytest.raises(OutputError) as error:
        audio_linux.open_linux_device()
    assert "pulseaudio-utils" in str(error.value)
    assert "pipewire" in str(error.value)
    assert INSTALLATION in str(error.value)
