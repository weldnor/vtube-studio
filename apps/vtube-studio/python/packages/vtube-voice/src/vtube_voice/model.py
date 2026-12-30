"""What the rest of the package knows about a model."""

from __future__ import annotations

from collections.abc import Callable, Sequence
from pathlib import Path
from typing import Any, Protocol

import numpy as np
import numpy.typing as npt

from .clean import Cleaner
from .files import MEANVC2, OPENVOICE, File
from .resample import Resampler, Samples

RATE = 48_000  # of the sound that comes in and goes out

Numbers = npt.NDArray[np.float32]  # a voice, as the model knows it


class NoGpuError(RuntimeError):
    """The model needs a GPU that this computer does not have."""


class Conversion(Protocol):
    """One stream of sound."""

    strength: float  # from 0, the voice of the user, to 1, the new one; not every model can do it

    def set_voice(self, voice: Numbers) -> None:
        """The voice to convert to. The first one comes before the sound."""

    @property
    def is_learning(self) -> bool:
        """The model does not know the voice of the user yet, so it gives silence."""

    def learn(self, samples: Samples) -> None:
        """Takes the voice of the user from a whole phrase, not from the stream."""

    def convert(self, samples: Samples) -> Samples:
        """Takes any number of samples and gives those that are ready, maybe none. Sample n that
        comes out is sample n that came in, in another voice."""

    def restart(self) -> None:
        """Forgets the sound, but not the voices. The next sample is the first one."""


class Model(Protocol):
    rate: int
    step_s: float  # so much sound is converted at once

    def describe(self, speech: Samples) -> Numbers:
        """The voice of a recording."""

    def time_step(self) -> float:
        """Converts `step_s` of sound that nobody hears. How long it took, in seconds."""

    def open(self) -> Conversion: ...


class Info:
    def __init__(
        self,
        title: str,
        files: Sequence[File],
        platforms: Sequence[str],
        load: Callable[[Any, Path], Model],
        rate: int,
    ) -> None:
        self.title = title
        self.files = files
        self.platforms = platforms
        self.load = load
        self.rate = rate


def _load_openvoice(ort: Any, folder: Path) -> Model:
    from .openvoice import OpenVoice

    return OpenVoice(ort, folder / "openvoice-v2")


def _load_meanvc2(ort: Any, folder: Path) -> Model:
    from .meanvc2 import MeanVC2

    return MeanVC2(ort, folder / "meanvc2")


GPU_MODEL = "openvoice"
CPU_MODEL = "meanvc2"
# Only the systems where a model was measured, see design.md of the change add-voice-replacement.
MODELS = {
    GPU_MODEL: Info("OpenVoice V2", OPENVOICE, ("win32",), _load_openvoice, 22_050),
    CPU_MODEL: Info("MeanVC2", MEANVC2, ("win32", "linux"), _load_meanvc2, 16_000),
}


class Stream:
    """Converts sound of `RATE`: gives back exactly as many samples as it got, some of them later."""

    def __init__(self, model: Model, conversion: Conversion) -> None:
        self.conversion = conversion
        self._into = Resampler(RATE, model.rate)
        self._back = Resampler(model.rate, RATE)
        self._cleaner = Cleaner(RATE)
        self.waiting = 0  # samples that came in and did not go out yet

    def listen(self, samples: Samples) -> None:
        """Takes the loudness of the user from a whole phrase, not from the stream."""
        self._cleaner.listen(samples)

    def convert(self, samples: Samples) -> Samples:
        self.waiting += len(samples)
        samples = self._cleaner.prepare(samples)
        result = self._back.convert(self.conversion.convert(self._into.convert(samples)))
        result = self._cleaner.finish(result[: self.waiting])
        self.waiting -= len(result)
        return result

    def restart(self) -> int:
        """Forgets the sound that did not go out yet, and tells how many samples that is."""
        lost, self.waiting = self.waiting, 0
        self.conversion.restart()
        self._cleaner.restart()
        self._into.reset()
        self._back.reset()
        return lost
