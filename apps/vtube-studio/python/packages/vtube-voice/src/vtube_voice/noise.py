"""The engine of "Noise removal"."""

from __future__ import annotations

import sys
from collections.abc import Callable
from pathlib import Path
from typing import Any, Protocol

from .denoise import RATE, Denoiser, DPDFNet, Network
from .files import DPDFNET, File, Store, data_dir
from .resample import Samples
from .worker import MOST_LATE_S, RUNTIME, SLOWEST, Give, Tell, Worker, load_runtime

MODEL = "dpdfnet"
# Only the systems where the model was measured, see design.md of the change add-noise-removal.
PLATFORMS = ("win32", "linux")


class TimedNetwork(Network, Protocol):
    """A network that can tell how fast it is."""

    @property
    def step_s(self) -> float: ...

    def time_step(self) -> float: ...


class NoiseEngine(Worker):
    """While the noise cannot be removed, the sound goes back as it came."""

    what = "Noise removal"

    def __init__(
        self,
        tell: Tell,
        give: Give,
        store: Store | None = None,
        runtime: File | None = RUNTIME,
        load: Callable[[Store, File], Any] = load_runtime,
        make: Callable[[Any, Path], TimedNetwork] = DPDFNet,
        system: str = sys.platform,
    ) -> None:
        store = store or Store(data_dir(), "noise")
        is_offered = system in PLATFORMS
        super().__init__(tell, give, store, {MODEL: "DPDFNet"}, runtime if is_offered else None)
        self._load = load
        self._make = make
        self._amount = 1.0
        self._network: TimedNetwork | None = None
        self._denoiser: Denoiser | None = None
        self._begin()

    def configure(self) -> None:
        self._change(lambda: setattr(self, "_wanted", ()))

    def set_amount(self, value: object) -> None:
        """From 0, the sound that came in, to 1, only what the model keeps. Works at once."""
        if isinstance(value, bool) or not isinstance(value, int | float) or not 0 <= value <= 1:
            raise ValueError("'amount' must be a number from 0 to 1")
        self._amount = float(value)

    def _prepare(self, *_: str) -> None:
        if self._runtime is None:
            raise self._not_here()
        if not self._get_files(MODEL, [DPDFNET]):
            return
        self._name = MODEL
        if self._network is None:
            self._show("loading")
            runtime = self._load(self._store, self._runtime)
            network = self._make(runtime, self._store.path(DPDFNET))
            if self._part_of_real_time(network.time_step, network.step_s) > SLOWEST:
                raise self._too_slow()
            self._network = network
        if self._denoiser is None:
            self._denoiser = Denoiser(self._network, self._amount)
        self._late.clear()
        self._show("working")

    def _stop_stream(self) -> None:
        if self._denoiser is not None and len(waiting := self._denoiser.restart()):
            self._give(waiting)
        self._denoiser = None

    def _convert(self, sound: Samples) -> None:
        if self._denoiser is None:
            self._give(sound)
            return
        if len(sound) > MOST_LATE_S * RATE:
            self._give(self._denoiser.restart())
            self._give(sound)
            if not self._was_busy:
                self._note_late()
            return
        self._denoiser.amount = self._amount
        if len(result := self._denoiser.convert(sound)):
            self._give(result)
