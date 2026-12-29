"""Keeps the sound between Godot, which sends it in bursts, and a device with a clock of its own."""

from __future__ import annotations

import threading
from collections import deque

import numpy as np
import numpy.typing as npt

RATE = 48_000
CHANNELS = 2
BLOCK = 480  # frames of one packet, 10 ms

Samples = npt.NDArray[np.float32]  # frames x channels

# Blocks come with the frames of Godot, several at once. This much sound hides the pauses between them.
BASE_S = 0.03
MAX_DELAY_S = 5.0
CAPACITY = 1 << 19  # frames, more than the longest delay
# How long the average level of the buffer takes to follow the real one.
AVERAGE_S = 1.0
# An error of the level is corrected in about this time, by a speed that nobody hears.
CORRECTION_S = 4.0
MAX_CORRECTION = 0.005
# With a bigger error, after a stall or another delay, a part is skipped or silence is added.
JUMP_S = 0.08
# A jump happens right after a part has come, when the buffer is fuller than on average.
PEAK_S = 0.015


class JitterBuffer:
    """`write` comes from the socket, `read` from the thread of the device."""

    def __init__(self, delay_s: float = 0.0, rate: int = RATE) -> None:
        self._rate = rate
        self._lock = threading.Lock()
        self._ring = np.zeros((CAPACITY, CHANNELS), np.float32)
        self._written = 0  # frames since the beginning
        self._position = 0.0  # of the next frame to play; between two frames when resampling
        self._marks: deque[tuple[int, int]] = deque()  # (first frame, its time) of the blocks
        self._average = 0.0
        self._is_playing = False
        self._wait_frames = 0  # silence that a longer delay adds
        self._delay_s = 0.0
        self.underruns = 0
        self.set_delay(delay_s)

    def set_delay(self, delay_s: float) -> None:
        with self._lock:
            old, self._delay_s = self._delay_s, min(max(delay_s, 0.0), MAX_DELAY_S)
            change = (self._delay_s - old) * self._rate
            if self._is_playing and change > 0:
                self._wait_frames += round(change)
            elif self._is_playing and change < 0:
                self._skip(-change)

    @property
    def target(self) -> float:
        """Frames that should wait here."""
        return (BASE_S + self._delay_s) * self._rate

    @property
    def level_ms(self) -> float:
        """On average: every part that comes and goes moves the real level."""
        return self._average * 1000 / self._rate if self._is_playing else 0.0

    def write(self, samples: Samples, timestamp_us: int) -> None:
        with self._lock:
            self._marks.append((self._written, timestamp_us))
            count = len(samples)
            start = self._written % CAPACITY
            head = min(count, CAPACITY - start)
            self._ring[start : start + head] = samples[:head]
            self._ring[: count - head] = samples[head:]
            self._written += count
            # Nobody reads, for example while the device opens. The frame before is for the resampling.
            self._position = max(self._position, float(self._written - CAPACITY + 1))
            self._forget_marks()

    def read(self, count: int) -> tuple[Samples, int | None]:
        """The next sound, and when its first frame was captured, or None for silence."""
        with self._lock:
            result = np.zeros((count, CHANNELS), np.float32)
            level = self._written - self._position
            if not self._is_playing:
                if level < self.target:
                    return result, None
                self._is_playing = True
                self._average = self.target
            silence = min(self._wait_frames, count)
            self._wait_frames -= silence
            wanted = count - silence
            if wanted == 0:
                return result, None
            speed = self._follow(level + self._wait_frames, count)
            positions = self._position + np.arange(wanted) * speed
            # The interpolation looks two frames ahead.
            ready = int(np.searchsorted(positions, self._written - 2))
            time_us = self._time_of(self._position)
            if ready:
                result[silence : silence + ready] = self._interpolate(positions[:ready])
            if ready < wanted:
                self.underruns += 1
                self._is_playing = False
                self._wait_frames = 0
                self._fade_out(result[: silence + ready])
                self._position = float(self._written)
            else:
                self._position += wanted * speed
            self._forget_marks()
            return result, time_us if ready else None

    def _follow(self, level: float, count: int) -> float:
        """The speed that brings the level back to its target."""
        self._average += (level - self._average) * min(1.0, count / (AVERAGE_S * self._rate))
        error = level - self.target
        if error > JUMP_S * self._rate:
            self._skip(error - PEAK_S * self._rate)
            return 1.0
        correction = (self._average - self.target) / (CORRECTION_S * self._rate)
        return 1.0 + min(max(correction, -MAX_CORRECTION), MAX_CORRECTION)

    def _skip(self, frames: float) -> None:
        """Frames that are not going to be played: first the silence, which was not played yet."""
        silence = min(self._wait_frames, round(frames))
        self._wait_frames -= silence
        self._position = min(self._position + frames - silence, float(self._written))
        self._average = self.target

    def _interpolate(self, positions: npt.NDArray[np.float64]) -> Samples:
        """Cubic, as a line between two frames would muffle the voice."""
        whole = np.floor(positions).astype(np.int64)
        t = (positions - whole).astype(np.float32)[:, None]
        if not t.any():
            return self._ring[whole % CAPACITY]
        a, b, c, d = (self._ring[(whole + shift) % CAPACITY] for shift in (-1, 0, 1, 2))
        result: Samples = b + 0.5 * t * (
            c - a + t * (2 * a - 5 * b + 4 * c - d + t * (3 * (b - c) + d - a))
        )
        return result

    def _fade_out(self, samples: Samples) -> None:
        """Without a click before the silence."""
        count = min(len(samples), self._rate // 500)
        if count:
            samples[-count:] *= np.linspace(1, 0, count, dtype=np.float32)[:, None]

    def _time_of(self, position: float) -> int | None:
        found = None
        for first, time_us in self._marks:
            if first > position:
                break
            found = time_us + round((position - first) * 1e6 / self._rate)
        return found

    def _forget_marks(self) -> None:
        while len(self._marks) > 1 and self._marks[1][0] <= self._position:
            self._marks.popleft()
