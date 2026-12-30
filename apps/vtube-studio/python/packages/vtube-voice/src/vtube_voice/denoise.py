"""DPDFNet, 48 kHz: takes sounds other than speech out of a voice, on the processor.

The network gets the spectrum of a window of 20 ms every 10 ms and gives a clean one back, four steps
later. Its memory is an input and an output.

DPDFNet is licensed under Apache-2.0, https://huggingface.co/Ceva-IP/DPDFNet.
"""

from __future__ import annotations

import time
from pathlib import Path
from typing import Any, Protocol

import numpy as np
import numpy.typing as npt

from .resample import Samples

RATE = 48_000
HOP = 480
WINDOW = 2 * HOP
AHEAD = 4 * HOP  # so much of the future the network hears before it answers
LATE = AHEAD + HOP  # samples that are held back, besides those of a step that is not whole yet
RAMP = 960  # samples from nothing to everything, when the amount changes

_SINE = np.sin(np.pi * (np.arange(WINDOW) + 0.5) / WINDOW)
# Its square and the one of the next window make 1 together.
SHAPE = np.sin(0.5 * np.pi * _SINE**2).astype(np.float32)

State = npt.NDArray[np.float32]
Spectrum = npt.NDArray[np.complex64]


class Network(Protocol):
    def begin(self) -> State: ...

    def run(self, spectrum: Spectrum, state: State) -> tuple[Spectrum, State]: ...


class DPDFNet:
    step_s = HOP / RATE

    def __init__(self, ort: Any, path: Path) -> None:
        options = ort.SessionOptions()
        options.log_severity_level = 3
        options.intra_op_num_threads = 1  # a step is too small to share
        options.inter_op_num_threads = 1
        self._session = ort.InferenceSession(str(path), options, providers=["CPUExecutionProvider"])
        about = self._session.get_modelmeta().custom_metadata_map
        self._begin = np.zeros(int(about["state_size"]), np.float32)
        start = 0
        for name in ("erb_norm", "spec_norm"):
            values = np.array(about[f"{name}_init"].split(","), np.float32)
            self._begin[start : start + len(values)] = values
            start += int(about[f"{name}_state_size"])

    def begin(self) -> State:
        return self._begin

    def run(self, spectrum: Spectrum, state: State) -> tuple[Spectrum, State]:
        numbers = spectrum.view(np.float32).reshape(1, 1, -1, 2)
        clean, state = self._session.run(None, {"spec": numbers, "state_in": state})
        return clean[0, 0, :, 0] + 1j * clean[0, 0, :, 1], state

    def time_step(self) -> float:
        """How long one step of sound that nobody hears takes, in seconds."""
        spectrum = np.full(WINDOW // 2 + 1, 1e-3, np.complex64)
        started = time.perf_counter()
        self.run(spectrum, self._begin)
        return time.perf_counter() - started


class Denoiser:
    """One stream of sound. Sample n that comes out is sample n that came in, without the noise."""

    def __init__(self, network: Network, amount: float = 1.0) -> None:
        self._network = network
        self.amount = amount  # from 0, the sound that came in, to 1, only what the network keeps
        self._dry: Samples = np.zeros(0, np.float32)  # came in and did not go out yet
        self.restart()

    def restart(self) -> Samples:
        """Forgets the sound and gives what did not go out, as it came. The next sample is the first."""
        waiting, self._dry = self._dry, np.zeros(0, np.float32)
        self._state = self._network.begin()
        self._input: Samples = np.zeros(HOP, np.float32)
        self._tail: Samples = np.zeros(HOP, np.float32)  # of the last window
        self._skip = LATE  # what the network says before the first sample
        self._mix = self.amount  # on its way to the amount
        return waiting

    @property
    def waiting(self) -> int:
        """Samples that came in and did not go out yet."""
        return len(self._dry)

    def convert(self, samples: Samples) -> Samples:
        """Takes any number of samples and gives those that are ready, maybe none."""
        self._input = np.concatenate((self._input, samples))
        self._dry = np.concatenate((self._dry, samples))
        parts = [np.zeros(0, np.float32)]
        start = 0
        while start + WINDOW <= len(self._input):
            parts.append(self._step(self._input[start : start + WINDOW]))
            start += HOP
        self._input = self._input[start:]
        clean = np.concatenate(parts)
        skipped = min(self._skip, len(clean))
        self._skip -= skipped
        clean = clean[skipped:]
        dry, self._dry = self._dry[: len(clean)], self._dry[len(clean) :]
        mix = self._ramp(len(clean))
        result: Samples = dry * (1 - mix) + clean * mix
        return result

    def _step(self, window: Samples) -> Samples:
        spectrum = np.fft.rfft(window * SHAPE).astype(np.complex64)
        spectrum, self._state = self._network.run(spectrum, self._state)
        clean = np.fft.irfft(spectrum, WINDOW).astype(np.float32) * SHAPE
        result: Samples = self._tail + clean[:HOP]
        self._tail = clean[HOP:]
        return result

    def _ramp(self, count: int) -> Samples:
        way = np.arange(1, count + 1, dtype=np.float32) / RAMP
        if self.amount >= self._mix:
            mix = np.minimum(self._mix + way, self.amount)
        else:
            mix = np.maximum(self._mix - way, self.amount)
        if count:
            self._mix = float(mix[-1])
        result: Samples = mix.astype(np.float32)
        return result
