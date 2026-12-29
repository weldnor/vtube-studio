import numpy as np
import pytest
from vtube_output.audio_buffer import BASE_S, BLOCK, PEAK_S, RATE, JitterBuffer, Samples

BLOCK_US = 10_000


def tone(start: int, count: int, hz: float = 440) -> Samples:
    wave = 0.5 * np.sin(2 * np.pi * hz * np.arange(start, start + count) / RATE)
    return np.repeat(wave[:, None], 2, axis=1).astype(np.float32)


class Line:
    """Godot and a device with their own clocks, without waiting for the real time."""

    def __init__(
        self, delay_s: float = 0.0, device_rate: float = 1.0, burst: int = 2, read: int = BLOCK
    ) -> None:
        self.buffer = JitterBuffer(delay_s)
        self.device_rate = device_rate
        self.burst = burst
        self.read = read
        self.time = 0.0  # seconds
        self.tone = [tone(i * BLOCK, BLOCK) for i in range(100)]  # a second, then it repeats
        self.sent = 0
        self.is_stuck = False
        self.delays: list[float] = []  # seconds from capture to playing

    def run(self, seconds: float) -> Samples:
        played = []
        end = self.time + seconds
        while self.time < end:
            captured = int(self.time * RATE) // BLOCK
            if not self.is_stuck and captured >= self.sent + self.burst:
                while self.sent < captured:
                    samples = self.tone[self.sent % 100]
                    self.buffer.write(samples, self.sent * BLOCK_US)
                    self.sent += 1
            samples, time_us = self.buffer.read(self.read)
            if time_us is not None:
                self.delays.append(self.time - time_us / 1e6)
            played.append(samples)
            self.time += self.read / RATE / self.device_rate
        return np.concatenate(played)


def test_steady_feed_has_no_underruns() -> None:
    line = Line()
    played = line.run(20)
    assert line.buffer.underruns == 0
    # The same tone, without clicks: a step between two frames is never bigger than in the tone.
    sound = played[RATE:, 0]
    assert np.abs(np.diff(sound)).max() < 0.5 * 2 * np.pi * 440 / RATE * 1.02
    assert np.abs(sound).max() == pytest.approx(0.5, abs=0.005)


def test_starts_with_silence_until_the_target() -> None:
    buffer = JitterBuffer()
    buffer.write(tone(0, BLOCK), 0)
    samples, time_us = buffer.read(BLOCK)
    assert time_us is None
    assert not samples.any()
    for i in range(1, 4):
        buffer.write(tone(i * BLOCK, BLOCK), i * BLOCK_US)
    samples, time_us = buffer.read(BLOCK)
    assert time_us == 0
    assert samples.any()


@pytest.mark.parametrize("device_rate", [1.001, 0.999])
def test_an_hour_with_a_drifting_clock(device_rate: float, monkeypatch: pytest.MonkeyPatch) -> None:
    # Only the times matter here.
    monkeypatch.setattr(JitterBuffer, "_interpolate", lambda _self, _positions: 0.0)
    # Bigger parts than in life, they only make the test faster.
    line = Line(0.08, device_rate, burst=4, read=4 * BLOCK)
    line.run(60)
    first = np.mean(line.delays[-500:])
    line.delays.clear()
    line.run(3600)
    assert line.buffer.underruns == 0
    delays = np.array(line.delays)
    assert np.abs(delays - first).max() < 0.02
    assert line.buffer.level_ms == pytest.approx(line.buffer.target * 1000 / RATE, abs=10)


def test_delay_is_added_and_changed_while_playing() -> None:
    line = Line()
    line.run(5)
    plain = line.delays[-1]
    line.buffer.set_delay(0.12)
    line.run(5)
    assert line.delays[-1] - plain == pytest.approx(0.12, abs=0.015)
    line.buffer.set_delay(0.04)
    line.run(5)
    assert line.delays[-1] - plain == pytest.approx(0.04, abs=0.015)
    assert line.buffer.underruns == 0


def test_a_stall_does_not_leave_a_delay() -> None:
    line = Line()
    line.run(5)
    plain = line.delays[-1]
    line.is_stuck = True
    silent = line.run(1)
    assert line.buffer.underruns == 1  # one gap, not one for every block
    assert not silent[RATE // 2 :].any()
    line.is_stuck = False
    line.run(5)
    assert line.delays[-1] == pytest.approx(plain, abs=0.015)
    assert line.buffer.underruns == 1


def test_nobody_reads() -> None:
    buffer = JitterBuffer()
    for i in range(3000):  # half a minute, longer than the ring
        buffer.write(tone(i * BLOCK, BLOCK), i * BLOCK_US)
    _, time_us = buffer.read(BLOCK)
    assert time_us == pytest.approx((3000 * BLOCK / RATE - BASE_S - PEAK_S) * 1e6, abs=100)
