"""Gets everything ready and converts the voice, in a thread of its own."""

from __future__ import annotations

import hashlib
import json
import logging
import sys
import wave
from collections.abc import Callable, Mapping
from pathlib import Path
from typing import Any

import numpy as np

from .files import File, Store, data_dir
from .model import CPU_MODEL, GPU_MODEL, MODELS, RATE, Conversion, Info, Model, NoGpuError, Stream
from .resample import Samples
from .speech import GOOD_S, SampleError, find_speech, read, read_sample
from .worker import MOST_LATE_S, RUNTIME, SLOWEST, Failure, Give, Tell, Worker, load_runtime

log = logging.getLogger("vtube.voice")

AUTO = "auto"
CHOICE = "choice.json"
VOICES = "voices"
VOICE_VERSION = 1  # another way to get the numbers of a voice needs another version

# Part of the real time that a model may take. The renderer needs the GPU too, so "Automatic" wants much
# more than enough.
FAST_ENOUGH = 0.6
PART = RATE // 4  # samples that are converted at once

NO_GPU = "This computer has no GPU that can run {title}. Choose MeanVC2, it needs none."


class Engine(Worker):
    """Silence stands for what was not converted."""

    what = "The voice changer"

    def __init__(
        self,
        tell: Tell,
        give: Give,
        store: Store | None = None,
        models: Mapping[str, Info] = MODELS,
        runtime: File | None = RUNTIME,
        load: Callable[[Store, File], Any] = load_runtime,
        system: str = sys.platform,
    ) -> None:
        titles = {name: info.title for name, info in models.items()}
        super().__init__(tell, give, store or Store(data_dir()), titles, runtime)
        self._load = load
        self._models = (
            {name: info for name, info in models.items() if system in info.platforms}
            if runtime is not None
            else {}
        )
        self._strength = 1.0
        # Used only by the thread.
        self._model: Model | None = None
        self._voice: Any = None
        self._speech_s = 0.0
        self._conversion: Conversion | None = None  # it goes on when only the voice changes
        self._stream: Stream | None = None
        self._begin()

    # --- For the server

    def configure(self, model: object, sample: object) -> None:
        if model != AUTO and model not in self._titles:
            raise ValueError(f"unknown model '{model}'")
        if not isinstance(sample, str):
            raise ValueError("'sample' must be a path")  # noqa: TRY004
        self._change(lambda: setattr(self, "_wanted", (model, sample)))

    def set_strength(self, value: object) -> None:
        """How much of the new voice is heard. Works at once, nothing is loaded again."""
        if isinstance(value, bool) or not isinstance(value, int | float) or not 0 <= value <= 1:
            raise ValueError("'strength' must be a number from 0 to 1")
        self._strength = float(value)

    def try_phrase(self, file: str, result: str) -> None:
        with self._condition:
            self._tasks.append(lambda: self._try(file, result))
            self._condition.notify_all()

    # --- Getting ready

    def _prepare(self, *settings: str) -> None:
        wanted, sample = settings
        if not self._models or self._runtime is None:
            raise self._not_here()
        name = self._choose(wanted)
        if name not in self._models:
            others = " or ".join(info.title for info in self._models.values())
            raise Failure(f"{self._titles[name]} is not available on this system. Use {others}.")
        if name != self._name:
            self._unload()
        if not self._get_files(name, self._models[name].files):
            return
        if wanted == AUTO and not self._remembered():
            is_fast = self._is_fast(name)
            if not is_fast and name == GPU_MODEL and CPU_MODEL in self._models:
                self._remember(CPU_MODEL)
                self._unload()
                self._prepare(wanted, sample)
                return
            if is_fast:
                self._remember(name)
        if not sample:
            self._stop_stream()
            self._show("no_sample", name)
            return
        if self._model is None:
            self._show("loading", name)
            self._load_model(name)
            self._check_speed(name)
        self._use_sample(name, Path(sample))

    def _choose(self, wanted: str) -> str:
        if wanted != AUTO:
            return wanted
        return self._remembered() or (GPU_MODEL if GPU_MODEL in self._models else CPU_MODEL)

    def _remembered(self) -> str:
        """What "Automatic" has decided on this computer, or an empty text."""
        try:
            data = json.loads((self._store.folder / CHOICE).read_text(encoding="utf-8"))
            name = data["model"]
        except (OSError, ValueError, KeyError, TypeError):
            return ""
        return name if name in self._models else ""

    def _remember(self, name: str) -> None:
        log.info("this computer gets %s", self._titles[name])
        self._store.folder.mkdir(parents=True, exist_ok=True)
        (self._store.folder / CHOICE).write_text(json.dumps({"model": name}), encoding="utf-8")

    def _load_model(self, name: str) -> None:
        assert self._runtime
        self._name = name
        info = self._models[name]
        try:
            self._model = info.load(self._load(self._store, self._runtime), self._store.folder)
        except NoGpuError as error:
            log.warning("%s: %s", info.title, error)
            raise Failure(NO_GPU.format(title=info.title)) from error

    def _load_of(self) -> float:
        """The part of the real time that the model takes."""
        assert self._model
        return self._part_of_real_time(self._model.time_step, self._model.step_s)

    def _is_fast(self, name: str) -> bool:
        self._show("loading", name)
        try:
            if self._model is None:
                self._load_model(name)
            return self._load_of() <= FAST_ENOUGH
        except Failure:
            return False

    def _check_speed(self, name: str) -> None:
        if self._load_of() > SLOWEST:
            self._unload()
            self._name = name
            raise self._too_slow()

    def _use_sample(self, name: str, path: Path) -> None:
        assert self._model
        try:
            self._voice, self._speech_s = self._describe(name, path)
        except SampleError as error:
            self._stop_stream()
            self._show("bad_sample", name, message=str(error))
            return
        if self._conversion is None:
            self._conversion = self._model.open()
        self._conversion.set_voice(self._voice)
        if self._stream is None:
            self._stream = Stream(self._model, self._conversion)
        self._late.clear()
        self._show_working()

    def _show_working(self) -> None:
        assert self._conversion
        self._show(
            "learning" if self._conversion.is_learning else "working",
            speech_s=round(self._speech_s, 1),
            is_short=self._speech_s < GOOD_S,
        )

    def _describe(self, name: str, path: Path) -> tuple[Any, float]:
        """The numbers of the voice in the file, and how long the speech there is."""
        assert self._model
        try:
            with path.open("rb") as stream:
                digest = hashlib.file_digest(stream, "sha256").hexdigest()
        except OSError as error:
            raise SampleError(f"The file '{path.name}' was not found.") from error
        kept = self._store.folder / VOICES / f"{digest}.{name}.{VOICE_VERSION}.npz"
        try:
            with np.load(kept) as data:
                return data["voice"], float(data["seconds"])
        except (OSError, ValueError, KeyError, EOFError):
            pass
        self._show("loading", name)
        speech, seconds = read_sample(path, self._model.rate)
        voice = self._model.describe(speech)
        kept.parent.mkdir(parents=True, exist_ok=True)
        np.savez(kept, voice=voice, seconds=seconds)
        return voice, seconds

    def _stop_stream(self) -> None:
        """What is on the way comes out as silence."""
        if self._stream is not None and (lost := self._stream.restart()):
            self._give(np.zeros(lost, np.float32))
        self._stream = None

    def _unload(self) -> None:
        self._stop_stream()
        self._model = self._conversion = self._voice = None
        self._name = ""

    # --- Sound

    def _convert(self, sound: Samples) -> None:
        if self._stream is None:
            self._give(np.zeros(len(sound), np.float32))
            return
        if len(sound) > MOST_LATE_S * RATE:
            self._give(np.zeros(self._stream.restart() + len(sound), np.float32))
            if not self._was_busy:
                self._note_late()
            return
        self._stream.conversion.strength = self._strength
        was_learning = self._stream.conversion.is_learning
        for start in range(0, len(sound), PART):
            result = self._stream.convert(sound[start : start + PART])
            if len(result):
                self._give(result)
        if was_learning and not self._stream.conversion.is_learning:
            self._show_working()

    def _try(self, file: str, result: str) -> None:
        error = ""
        try:
            self._convert_phrase(Path(file), Path(result))
        except (SampleError, Failure) as problem:
            error = str(problem)
        except Exception as problem:
            log.exception("cannot convert a phrase")
            error = f"The phrase cannot be converted: {problem}"
        self._was_busy = True
        self._tell({"type": "converted", "file": file, "result": result, "error": error})

    def _convert_phrase(self, file: Path, result: Path) -> None:
        if self._model is None or self._stream is None:
            raise Failure("The voice changer is not ready.")
        phrase = read(file, RATE)
        if not find_speech(phrase, RATE).any():
            raise Failure("No speech was heard.")
        conversion = self._model.open()
        conversion.set_voice(self._voice)
        conversion.strength = self._strength
        conversion.learn(read(file, self._model.rate))
        stream = Stream(self._model, conversion)
        stream.listen(phrase)
        parts = [np.zeros(0, np.float32)]
        rest = np.concatenate((phrase, np.zeros(2 * RATE, np.float32)))  # pushes the end out
        for start in range(0, len(rest), PART):
            parts.append(stream.convert(rest[start : start + PART]))
        converted = np.concatenate(parts)[: len(phrase)]
        with wave.open(str(result), "wb") as output:
            output.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
            output.writeframes((np.clip(converted, -1, 1) * 32767).astype("<i2").tobytes())
