"""Places blocks of sound on the time line of a video."""

from __future__ import annotations

from collections import deque

import numpy as np

from .audio_buffer import CHANNELS, RATE, Samples

# The sound may come this much later than the picture of the same moment. A place that is still
# empty after that becomes silence, so the file does not wait for sound that never comes.
MAX_LATE_S = 1.0
# A new frame moves the relation of the clocks by this part of the difference.
CLOCK_GAIN = 0.05
# The clock of the computer was set: do not follow slowly.
CLOCK_JUMP_S = 0.25
# Blocks of a steady sound go one after another, also when their times are not exact. More than this
# is a gap or an overlap.
MAX_ERROR_S = 0.1
ERROR_GAIN = 0.1
STRETCH_GAIN = 0.02
MAX_STRETCH = 4  # samples in a block, less than 1%
QUEUE = 1000  # blocks, 10 seconds


class Soundtrack:
    """`write` may be called from another thread, the rest belongs to the thread of the video.

    Blocks and frames have times of the same clock, but the place of a frame in the video follows
    the clock of the recording. So a block goes where a frame with its time would be.
    """

    def __init__(self) -> None:
        self._blocks: deque[tuple[Samples, int, int]] = deque(maxlen=QUEUE)
        self._offset: float | None = None  # place in the video minus time, in seconds
        self._last_frame = -1
        self._next = -1  # sequence number of the block that continues the sound
        self._error = 0.0  # smoothed, in samples
        self._length = 0  # samples given to `take` and waiting for it
        self._ready: list[Samples] = []

    def write(self, samples: Samples, timestamp_us: int, sequence: int) -> None:
        self._blocks.append((samples, timestamp_us, sequence))

    def show(self, timestamp_us: int, place: float) -> None:
        """The frame with this time is `place` seconds from the beginning of the video."""
        if timestamp_us == self._last_frame:
            return  # the old frame was repeated, it says nothing about the clocks
        self._last_frame = timestamp_us
        offset = place - timestamp_us / 1e6
        if self._offset is None or abs(offset - self._offset) > CLOCK_JUMP_S:
            self._offset = offset
        else:
            self._offset += (offset - self._offset) * CLOCK_GAIN

    def take(self, place: float) -> Samples:
        """The sound that continues what was taken before, while the video is at `place`."""
        while self._blocks and self._offset is not None:
            samples, timestamp_us, sequence = self._blocks.popleft()
            self._put(samples, timestamp_us / 1e6 + self._offset, sequence)
        self._fill(round((place - MAX_LATE_S) * RATE))
        return self._flush()

    def finish(self, place: float) -> Samples:
        """The rest: the sound ends together with the video."""
        rest = self.take(place)
        end = round(place * RATE)
        extra = self._length - end
        if extra > 0:
            return rest[: max(0, len(rest) - extra)]
        self._fill(end)
        return np.concatenate([rest, self._flush()])

    def _put(self, samples: Samples, start: float, sequence: int) -> None:
        error = start * RATE - self._length
        if sequence != self._next or abs(error) > MAX_ERROR_S * RATE:
            self._error = 0.0
            if error > 0:
                self._fill(round(start * RATE))
            else:
                samples = samples[round(-error) :]
        else:
            self._error += (error - self._error) * ERROR_GAIN
            change = round(max(-MAX_STRETCH, min(MAX_STRETCH, self._error * STRETCH_GAIN)))
            if change and len(samples) > 2 * MAX_STRETCH:
                samples = _stretch(samples, len(samples) + change)
                self._error -= change
        self._next = sequence + 1
        self._add(samples)

    def _fill(self, end: int) -> None:
        if end > self._length:
            self._add(np.zeros((end - self._length, CHANNELS), np.float32))

    def _add(self, samples: Samples) -> None:
        self._ready.append(samples)
        self._length += len(samples)

    def _flush(self) -> Samples:
        ready, self._ready = self._ready, []
        return np.concatenate(ready) if ready else np.zeros((0, CHANNELS), np.float32)


def _stretch(samples: Samples, size: int) -> Samples:
    places = np.linspace(0, len(samples) - 1, size)
    channels = [np.interp(places, np.arange(len(samples)), channel) for channel in samples.T]
    return np.stack(channels, axis=1).astype(np.float32)
