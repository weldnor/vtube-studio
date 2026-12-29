"""Another sample rate for sound that comes in parts."""

from __future__ import annotations

import math

import numpy as np
import numpy.typing as npt

Samples = npt.NDArray[np.float32]  # mono

CROSSINGS = 16  # of the filter, on each side
KAISER = 8.0
PASS = 0.94  # of the lower half rate


class Resampler:
    """Sample n of the result is the sound at the same moment as n * source / target of the input.
    The filter looks ahead, so the last samples come with the next part."""

    def __init__(self, source: int, target: int) -> None:
        common = math.gcd(source, target)
        self._up, self._down = target // common, source // common
        self._is_same = source == target
        cutoff = PASS * min(1.0, target / source)
        self._half = math.ceil(CROSSINGS / cutoff)
        offsets = np.arange(-self._half + 1, self._half + 1)
        away = offsets[None, :] - np.arange(self._up)[:, None] / self._up
        window = np.i0(KAISER * np.sqrt(np.clip(1 - (away / self._half) ** 2, 0, 1))) / np.i0(
            KAISER
        )
        table = np.sinc(away * cutoff) * window
        self._table = (table / table.sum(axis=1, keepdims=True)).astype(np.float32)
        self.reset()

    def reset(self) -> None:
        self._buffer: Samples = np.zeros(self._half - 1, np.float32)
        self._phase = 0  # of the next sample, in 1 / up of an input sample from the buffer start

    def convert(self, samples: Samples) -> Samples:
        if self._is_same:
            return samples
        self._buffer = np.concatenate((self._buffer, samples))
        width = 2 * self._half
        # The first sample of the window of sample k is (phase + k * down) // up.
        last = (len(self._buffer) - width + 1) * self._up - 1
        count = max(0, (last - self._phase) // self._down + 1)
        if count == 0:
            return np.zeros(0, np.float32)
        places = self._phase + np.arange(count) * self._down
        starts, phases = np.divmod(places, self._up)
        windows = np.lib.stride_tricks.sliding_window_view(self._buffer, width)[starts]
        result: Samples = np.einsum("ij,ij->i", windows, self._table[phases]).astype(np.float32)
        after = self._phase + count * self._down
        used = min(after // self._up, len(self._buffer))
        self._phase = after - used * self._up
        self._buffer = self._buffer[used:]
        return result
