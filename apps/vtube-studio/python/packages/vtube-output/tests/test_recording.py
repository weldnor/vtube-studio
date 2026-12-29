import os
import socket
import subprocess
import sys
import threading
import time
from collections.abc import Callable
from datetime import datetime
from pathlib import Path
from typing import Any

import av
import numpy as np
import pytest
from vtube_output import recording
from vtube_output.audio_buffer import BLOCK, RATE
from vtube_output.output import Output
from vtube_output.recording import Recording, free_path
from vtube_output.sinks import Frame, Mode, OutputError
from vtube_protocol import (
    PacketType,
    now_us,
    pack_audio,
    pack_control,
    pack_image,
    pack_sent,
    read_packet,
    unpack_control,
)

SIZE = {"width": 64, "height": 36, "fps": 30}


def mode(folder: Path, width: int = 64, height: int = 36, fps: float = 30) -> Mode:
    return Mode(width, height, fps, file=str(folder / "New Year"))


def picture(color: tuple[int, int, int], width: int = 64, height: int = 36) -> Frame:
    return np.full((height, width, 3), color, np.uint8)


def read(path: Path | str) -> tuple[list[Frame], list[float]]:
    with av.open(str(path)) as container:
        found = [(f.to_ndarray(format="rgb24"), f.time) for f in container.decode(video=0)]
    return [frame for frame, _ in found], [time or 0.0 for _, time in found]


@pytest.fixture
def clock(monkeypatch: pytest.MonkeyPatch) -> Callable[[float], None]:
    """Sets the time that the recording sees."""
    now = [100.0]
    monkeypatch.setattr(recording.time, "monotonic", lambda: now[0])

    def set_time(seconds: float) -> None:
        now[0] = 100.0 + seconds

    return set_time


def test_colors_and_times(tmp_path: Path, clock: Callable[[float], None]) -> None:
    sink = Recording(mode(tmp_path / "new folder"))
    colors = [(200, 30, 30), (30, 200, 30), (30, 30, 200)]
    for i in range(30):
        clock(i / 30 + 0.004 * (i % 3))  # frames never come exactly on time
        sink.send(picture(colors[i // 10]))
    sink.close()
    frames, times = read(sink.name)
    assert len(frames) == 30
    assert times == pytest.approx([i / 30 for i in range(30)], abs=0.001)
    for i, color in ((5, colors[0]), (15, colors[1]), (25, colors[2])):
        assert np.abs(frames[i][18, 32].astype(int) - color).max() <= 6
    with av.open(sink.name) as container:
        context = container.streams.video[0].codec_context
        assert (context.name, context.pix_fmt, int(context.colorspace)) == ("h264", "yuv420p", 1)


def test_video_lasts_as_long_as_the_recording(
    tmp_path: Path, clock: Callable[[float], None]
) -> None:
    sink = Recording(mode(tmp_path))
    clock(0.0)
    sink.send(picture((10, 10, 10)))
    clock(2.0)  # the computer was busy
    for _ in range(5):  # and then frames came all at once
        sink.send(picture((200, 200, 200)))
    sink.close()
    _, times = read(sink.name)
    assert times[1] == pytest.approx(2.0, abs=0.02)
    assert times[-1] < 2.1


def test_odd_size(tmp_path: Path) -> None:
    sink = Recording(mode(tmp_path, 65, 37))
    sink.send(picture((0, 0, 0), 65, 37))
    sink.close()
    assert read(sink.name)[0][0].shape == (36, 64, 3)


def test_no_frames_no_file(tmp_path: Path) -> None:
    Recording(mode(tmp_path)).close()
    assert list(tmp_path.iterdir()) == []


def test_names(tmp_path: Path) -> None:
    now = datetime(2026, 12, 25, 14, 30, 5)
    first = free_path(str(tmp_path / "New Year"), now)
    assert first.name == "New Year 2026-12-25 14-30-05.mp4"
    first.touch()
    assert free_path(str(tmp_path / "New Year"), now).name.endswith("05 (2).mp4")
    with pytest.raises(OutputError, match="full path"):
        free_path("videos/New Year")


def test_folder_that_cannot_be_made(tmp_path: Path) -> None:
    (tmp_path / "file").touch()
    with pytest.raises(OutputError, match="Cannot create the file"):
        Recording(mode(tmp_path / "file"))


def test_killed_process_leaves_a_video(tmp_path: Path) -> None:
    code = """
import os, sys, time
import numpy as np
from vtube_output import recording
from vtube_output.audio_buffer import BLOCK, RATE
from vtube_output.sinks import Mode
now = 0.0
recording.time.monotonic = lambda: now
sink = recording.Recording(Mode(64, 36, 30, file=sys.argv[1]))
for i in range(300):
    now = i / 30
    sink.send(np.random.randint(0, 255, (36, 64, 3), np.uint8))
print(sink.name, flush=True)
os._exit(1)
"""
    env = {**os.environ, "PYTHONIOENCODING": "utf-8"}
    done = subprocess.run(
        [sys.executable, "-c", code, str(tmp_path / "x")],
        capture_output=True,
        encoding="utf-8",
        env=env,
        check=False,
    )
    assert done.returncode == 1, done.stderr
    frames, _ = read(done.stdout.strip())
    assert len(frames) >= 240  # of 300: x264 holds some, and the last fragment is not finished


def test_recording_over_the_protocol(tmp_path: Path) -> None:
    output = Output(0, Recording)
    thread = threading.Thread(target=output.run)
    thread.start()
    with socket.create_connection(("127.0.0.1", output.port), timeout=5) as client:
        stream = client.makefile("rb")

        def expect(kind: str) -> dict[str, object]:
            while True:
                message = unpack_control(read_packet(stream.read)[1])
                if message["type"] == kind:
                    return message

        def open_file(name: str, **changes: int) -> str:
            message = {"type": "open", "output": "recording", "file": str(tmp_path / name)}
            client.sendall(pack_control({**message, **SIZE, **changes}))
            return str(expect("ack")["device"])

        path = open_file("One")
        # Another project does not cut the video.
        assert open_file("Two") == path
        payload = picture((90, 90, 90)).tobytes()
        for number in range(1, 16):
            client.sendall(
                pack_sent(number, outputs=["another", "recording"])
                + pack_image(PacketType.VIDEO, number, now_us(), 64, 36, payload)
            )
            time.sleep(1 / 30)
        second = open_file("Two", fps=60)
        assert second != path  # another format does
        client.sendall(pack_control({"type": "close", "output": "recording"}))
        assert expect("ack")["of"] == "close"
        frames, _ = read(path)
        assert len(frames) >= 10
        assert frames[0].min() > 60  # not the placeholder
        assert Path(second).exists()
        client.sendall(
            pack_control({"type": "open", "output": "recording", "file": "relative", **SIZE})
        )
        error = expect("error")
        assert error["code"] == "recording_unavailable"
        assert "full path" in str(error["message"])
    output.stop()
    thread.join(timeout=5)
    assert not thread.is_alive()


EPOCH = 1_700_000_000_000_000


def with_sound(folder: Path) -> Mode:
    return Mode(64, 36, 30, file=str(folder / "Sound"), has_sound=True)


def read_sound(path: str) -> np.ndarray:
    """The left channel from the beginning of the video, silence where the file has nothing."""
    parts = []
    with av.open(path) as container:
        for block in container.decode(audio=0):
            parts.append((round((block.time or 0.0) * RATE), block.to_ndarray()[0]))
    sound = np.zeros(max(start + len(part) for start, part in parts), np.float32)
    for start, part in parts:
        sound[max(start, 0) : start + len(part)] = part[max(-start, 0) :]
    return sound


def record(
    folder: Path,
    clock: Callable[[float], None],
    seconds: float,
    events: list[float],
    audio_rate: float = 1.0,
    video_rate: float = 1.0,
    lost: tuple[float, float] = (0.0, 0.0),
    sound_from: float = 0.0,
) -> str:
    """A flash and a click at each of `events`. The picture arrives 80 ms after its time, the sound
    30 ms. The clock of the microphone is `audio_rate` and that of the recording is `video_rate`
    times faster than the clock of the timestamps."""
    sink = Recording(with_sound(folder))
    block = BLOCK / RATE / audio_rate  # seconds of one block
    number = round(sound_from / block)
    for i in range(round(seconds * 30)):
        taken = i / 30
        now = taken + 0.08
        while number * block + block + 0.03 <= now:
            start = number * block
            samples = np.zeros((BLOCK, 2), np.float32)
            for event in events:
                at = round((event - start) * RATE * audio_rate)
                if -48 < at < BLOCK:
                    samples[max(at, 0) : at + 48] = 0.8
            if not lost[0] <= start < lost[1]:
                jitter = 4000 * (number % 3 - 1)  # the times of blocks are not exact
                sink.hear(samples, EPOCH + round(start * 1e6) + jitter, number)
            number += 1
        clock(now * video_rate)
        is_flash = any(event <= taken + 1e-6 < event + 0.1 for event in events)
        sink.send(picture((255, 255, 255) if is_flash else (0, 0, 0)), EPOCH + round(taken * 1e6))
    sink.close()
    return sink.name


def offsets(path: str, events: list[float]) -> list[float]:
    """How much later than its flash each click is, in seconds."""
    frames, times = read(path)
    light = np.array([frame.mean() for frame in frames]) > 128
    flashes = [times[i] for i in range(1, len(light)) if light[i] and not light[i - 1]]
    loud = np.flatnonzero(np.abs(read_sound(path)) > 0.3)
    clicks = [loud[0], *loud[1:][np.diff(loud) > RATE // 10]]
    assert len(flashes) == len(clicks) == len(events)
    return [click / RATE - flash for click, flash in zip(clicks, flashes, strict=True)]


@pytest.mark.parametrize(
    ("audio_rate", "video_rate", "lost"),
    [
        (1.0, 1.0, (0.0, 0.0)),
        (1.001, 1.0, (0.0, 0.0)),
        (0.999, 1.0, (0.0, 0.0)),
        (1.0, 1.001, (0.0, 0.0)),
        (1.0, 1.0, (20.0, 20.03)),
        (1.001, 0.999, (20.0, 27.5)),
    ],
)
def test_sound_is_in_sync(
    tmp_path: Path,
    clock: Callable[[float], None],
    audio_rate: float,
    video_rate: float,
    lost: tuple[float, float],
) -> None:
    events = [1.0, 19.0, 28.0, 45.0, 62.0]
    path = record(tmp_path, clock, 64, events, audio_rate, video_rate, lost)
    found = offsets(path, events)
    print("offsets, ms:", [round(float(offset) * 1000, 1) for offset in found])
    assert max(abs(offset) for offset in found) < 0.04
    if lost[1] - lost[0] > 1:
        gap = read_sound(path)[int(21 * RATE) : int(27 * RATE)]
        assert np.abs(gap).max() < 0.01


def test_late_sound_and_the_length(tmp_path: Path, clock: Callable[[float], None]) -> None:
    path = record(tmp_path, clock, 6, [4.0], sound_from=3.0)
    assert abs(offsets(path, [4.0])[0]) < 0.04
    assert len(read_sound(path)) / RATE == pytest.approx(6, abs=0.05)
    assert read(path)[1][-1] == pytest.approx(6 - 1 / 30, abs=0.04)


def test_no_sound_comes(tmp_path: Path, clock: Callable[[float], None]) -> None:
    path = record(tmp_path, clock, 3, [], sound_from=100.0)
    assert len(read(path)[0]) == 90
    sound = read_sound(path)
    assert len(sound) / RATE == pytest.approx(3, abs=0.05)
    assert np.abs(sound).max() < 0.001
    Recording(with_sound(tmp_path / "empty")).close()
    assert list((tmp_path / "empty").iterdir()) == []


def test_killed_process_leaves_a_video_with_sound(tmp_path: Path) -> None:
    code = """
import os, sys
import numpy as np
from vtube_output import recording
from vtube_output.sinks import Mode
now = 0.0
recording.time.monotonic = lambda: now
sink = recording.Recording(Mode(64, 36, 30, file=sys.argv[1], has_sound=True))
for i in range(300):
    now = i / 30
    if i < 150:  # then the microphone is gone
        for k in range(i * 10 // 3, (i + 1) * 10 // 3):
            sink.hear(np.full((480, 2), 0.2, np.float32), k * 10_000, k)
    sink.send(np.random.randint(0, 255, (36, 64, 3), np.uint8), i * 1_000_000 // 30)
print(sink.name, flush=True)
os._exit(1)
"""
    env = {**os.environ, "PYTHONIOENCODING": "utf-8"}
    done = subprocess.run(
        [sys.executable, "-c", code, str(tmp_path / "x")],
        capture_output=True,
        encoding="utf-8",
        env=env,
        check=False,
    )
    assert done.returncode == 1, done.stderr
    path = done.stdout.strip()
    assert len(read(path)[0]) >= 210
    assert len(read_sound(path)) / RATE > 7


@pytest.mark.parametrize("sound", [True, False])
def test_sound_over_the_protocol_only_when_asked(tmp_path: Path, sound: bool) -> None:
    output = Output(0, Recording)
    thread = threading.Thread(target=output.run, daemon=True)
    thread.start()
    with socket.create_connection(("127.0.0.1", output.port), timeout=5) as client:
        stream = client.makefile("rb")
        message = {"type": "open", "output": "recording", "file": str(tmp_path / "x"), **SIZE}
        client.sendall(pack_control({**message, "sound": sound} if sound else message))

        def expect(of: str) -> dict[str, Any]:
            while True:
                message = unpack_control(read_packet(stream.read)[1])
                if message.get("of") == of:
                    return message

        path = str(expect("open")["device"])
        payload = picture((90, 90, 90)).tobytes()
        block = np.full((BLOCK, 2), 0.25, np.float32)
        for number in range(30):
            for i in range(3):
                client.sendall(pack_audio(number * 3 + i, now_us(), block))
            client.sendall(
                pack_sent(number, outputs=["recording"])
                + pack_image(PacketType.VIDEO, number, now_us(), 64, 36, payload)
            )
            time.sleep(0.03)
        client.sendall(pack_control({"type": "close", "output": "recording"}))
        expect("close")
        with av.open(path) as container:
            assert len(container.streams.audio) == int(sound)
        if sound:
            assert np.abs(read_sound(path)).max() > 0.2
    output.stop()
    thread.join(timeout=5)
