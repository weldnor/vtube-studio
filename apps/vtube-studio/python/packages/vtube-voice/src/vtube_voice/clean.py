"""Gives a model speech of an even loudness, and makes the pauses of what it says silent.

A model is made for speech of a usual loudness, and it turns the faint noise of a room into a buzz. The
pauses are found in the sound that comes in and silenced in the sound that goes out. That one is later, so
the beginning of a word is known before it is heard, and nothing has to wait for the gate.
"""

from __future__ import annotations

from collections import deque

import numpy as np

from .resample import Samples
from .speech import FRAME_S, LEAST_CONTRAST_DB, LOUD_FRAMES, QUIETEST_DB

HISTORY_S = 10.0
# A frame is speech when it is this much over the noise. Speech without pauses looks like noise too, so
# what is not much quieter than the voice is always speech.
OVER_NOISE_DB = 9.0
UNDER_VOICE_DB = 20.0
# What stays open around the speech, in frames.
BEFORE = 4
AFTER = 10

# Of the loudest half a second, like in `find_speech`.
VOICE_DB = -18.0
MOST_GAIN_DB = 24.0
LEAST_GAIN_DB = -18.0
GAIN_DB_PER_S = 10.0


class Cleaner:
    """Sample n of `finish` is sample n of `prepare`, in another voice."""

    def __init__(self, rate: int) -> None:
        self._size = int(FRAME_S * rate)
        self._levels: deque[float] = deque(maxlen=round(HISTORY_S / FRAME_S))
        self._voice_db: float | None = None  # stays the same in a long pause
        self._gain_db: float | None = None
        self.restart()

    def restart(self) -> None:
        """Forgets the sound, but not how loud the voice and the room are."""
        self._part: list[Samples] = []  # of a frame that is not whole yet
        self._part_size = 0
        self._gain = self._next_gain = self._factor()
        self._speech: list[bool] = []  # frames, the first one is `_first`
        self._first = 0
        self._given = 0  # samples
        self._opened = self._next_opened = 1.0

    def listen(self, samples: Samples) -> None:
        """Learns the loudness from a whole phrase."""
        for start in range(0, len(samples) - self._size + 1, self._size):
            self._note(samples[start : start + self._size])
        self._gain_db = self._wanted_gain()
        self._gain = self._next_gain = self._factor()

    def prepare(self, samples: Samples) -> Samples:
        """The same samples, as loud as the model likes it."""
        result = samples.copy()
        start = 0
        while start < len(samples):
            count = min(self._size - self._part_size, len(samples) - start)
            part = samples[start : start + count]
            result[start : start + count] *= self._ramp(
                self._gain, self._next_gain, self._part_size, count
            )
            self._part.append(part)
            self._part_size += count
            start += count
            if self._part_size == self._size:
                self._speech.append(self._note(np.concatenate(self._part)))
                self._part, self._part_size = [], 0
                self._move_gain()
        return result

    def finish(self, samples: Samples) -> Samples:
        """The converted samples with silent pauses."""
        result = samples.copy()
        start = 0
        while start < len(samples):
            frame, place = divmod(self._given, self._size)
            if place == 0:
                self._opened, self._next_opened = self._next_opened, float(self._is_open(frame))
            count = min(self._size - place, len(samples) - start)
            result[start : start + count] *= self._ramp(
                self._opened, self._next_opened, place, count
            )
            self._given += count
            start += count
        return result

    def _ramp(self, first: float, last: float, place: int, count: int) -> Samples:
        """`count` samples from `place` of a frame, on the way from `first` to `last`."""
        way = np.arange(place + 1, place + count + 1, dtype=np.float32) / self._size
        result: Samples = (first + (last - first) * way).astype(np.float32)
        return result

    def _is_open(self, frame: int) -> bool:
        old = max(0, frame - AFTER - self._first)
        del self._speech[:old]
        self._first += old
        # A frame that did not come as a whole yet may be speech.
        if frame >= self._first + len(self._speech):
            return True
        return any(self._speech[: frame + BEFORE + 1 - self._first])

    def _note(self, frame: Samples) -> bool:
        """Whether the frame is speech. Everything is, until there was a voice to compare with."""
        level = float(10 * np.log10(np.mean(np.square(frame, dtype=np.float64)) + 1e-12))
        self._levels.append(level)
        if len(self._levels) <= LOUD_FRAMES:
            return True
        levels = np.sort(self._levels)
        noise = float(levels[len(levels) // 10])
        loud = float(levels[-LOUD_FRAMES])
        is_clear = loud >= QUIETEST_DB and loud - noise >= LEAST_CONTRAST_DB
        if self._voice_db is None:
            if not is_clear:
                return True
            self._voice_db = loud
        border = min(noise + OVER_NOISE_DB, self._voice_db - UNDER_VOICE_DB)
        is_speech = level > max(border, QUIETEST_DB)
        # In a pause the words leave the history one by one, and the rest would look like a quiet voice.
        if is_speech and is_clear:
            self._voice_db = loud
        return is_speech

    def _wanted_gain(self) -> float | None:
        if self._voice_db is None:
            return None
        return min(max(VOICE_DB - self._voice_db, LEAST_GAIN_DB), MOST_GAIN_DB)

    def _move_gain(self) -> None:
        wanted = self._wanted_gain()
        if wanted is not None:
            if self._gain_db is None:
                self._gain_db = wanted
            step = GAIN_DB_PER_S * FRAME_S
            self._gain_db += min(max(wanted - self._gain_db, -step), step)
        self._gain, self._next_gain = self._next_gain, self._factor()

    def _factor(self) -> float:
        return 1.0 if self._gain_db is None else float(10 ** (self._gain_db / 20))
