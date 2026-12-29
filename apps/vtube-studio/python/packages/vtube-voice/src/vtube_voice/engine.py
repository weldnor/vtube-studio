"""Gets everything ready and converts the voice, in a thread of its own."""

from __future__ import annotations

import hashlib
import importlib
import json
import logging
import sys
import threading
import time
import wave
from collections import deque
from collections.abc import Callable, Mapping
from pathlib import Path
from typing import Any

import numpy as np

from .files import DownloadError, File, Stopped, Store, data_dir, runtime_file
from .model import CPU_MODEL, GPU_MODEL, MODELS, RATE, Conversion, Info, Model, NoGpuError, Stream
from .resample import Samples
from .speech import GOOD_S, SampleError, find_speech, read, read_sample

log = logging.getLogger("vtube.voice")

AUTO = "auto"
CHOICE = "choice.json"
VOICES = "voices"
VOICE_VERSION = 1  # another way to get the numbers of a voice needs another version

RUNTIME = runtime_file()

STEPS = 12
WARM_UP = 3
# Parts of the real time that a model may take. The renderer needs the GPU too, so "Automatic" wants
# much more than enough.
FAST_ENOUGH = 0.6
SLOWEST = 0.9
# Sound that waits longer than this is given up, or the voice would stay late for good.
MOST_LATE_S = 1.0
# So many times in this time, and the computer is too slow.
MOST_LATE_TIMES = 3
LATE_WINDOW_S = 30.0
PART = RATE // 4  # samples that are converted at once
PROGRESS_EVERY_S = 0.2

TOO_SLOW = "This computer is too slow for {title}."
NO_GPU = "This computer has no GPU that can run {title}. Choose MeanVC2, it needs none."


class _Failure(Exception):
    """The text is shown to the user."""


def load_runtime(store: Store, file: File) -> Any:
    folder = str(store.path(file))
    if folder not in sys.path:
        sys.path.append(folder)
    importlib.invalidate_caches()
    return importlib.import_module("onnxruntime")


class Engine:
    """`tell` gets the messages for Godot, `give` the converted sound. Exactly as many samples go out as
    came in: silence stands for what was not converted."""

    def __init__(
        self,
        tell: Callable[[dict[str, Any]], None],
        give: Callable[[Samples], None],
        store: Store | None = None,
        models: Mapping[str, Info] = MODELS,
        runtime: File | None = RUNTIME,
        load: Callable[[Store, File], Any] = load_runtime,
        system: str = sys.platform,
    ) -> None:
        self._tell = tell
        self._give = give
        self._store = store or Store(data_dir())
        self._runtime = runtime
        self._load = load
        self._models = (
            {name: info for name, info in models.items() if system in info.platforms}
            if runtime is not None
            else {}
        )
        self._titles = {name: info.title for name, info in models.items()}
        # Shared with the callers, guarded by the condition.
        self._condition = threading.Condition()
        self._is_closed = False
        self._is_changed = False
        self._wanted: tuple[str, str] | None = None  # model or AUTO, path of the sample
        self._agreed: set[str] = set()
        self._sound: deque[Samples] = deque()
        self._phrases: deque[tuple[str, str]] = deque()
        # Used only by the thread.
        self._name = ""  # of the model that is loaded
        self._model: Model | None = None
        self._voice: Any = None
        self._speech_s = 0.0
        self._conversion: Conversion | None = None  # it goes on when only the voice changes
        self._stream: Stream | None = None
        self._late: deque[float] = deque()
        self._was_busy = False  # with something else, so the sound had to wait
        self._thread = threading.Thread(target=self._run, name="voice", daemon=True)
        self._thread.start()

    # --- For the server

    def configure(self, model: object, sample: object) -> None:
        if model != AUTO and model not in self._titles:
            raise ValueError(f"unknown model '{model}'")
        if not isinstance(sample, str):
            raise ValueError("'sample' must be a path")  # noqa: TRY004
        self._change(lambda: setattr(self, "_wanted", (model, sample)))

    def agree(self, model: object) -> None:
        """The user lets the files of this model be downloaded."""
        self._change(lambda: self._agreed.add(str(model)))

    def retry(self) -> None:
        self._change(lambda: None)

    def write(self, samples: Samples) -> None:
        with self._condition:
            self._sound.append(samples)
            self._condition.notify_all()

    def try_phrase(self, file: str, result: str) -> None:
        with self._condition:
            self._phrases.append((file, result))
            self._condition.notify_all()

    def close(self) -> None:
        with self._condition:
            self._is_closed = True
            self._condition.notify_all()
        self._thread.join(timeout=5)

    def _change(self, action: Callable[[], object]) -> None:
        with self._condition:
            action()
            self._is_changed = True
            self._condition.notify_all()

    # --- The thread

    def _run(self) -> None:
        while True:
            with self._condition:
                self._condition.wait_for(
                    lambda: self._is_closed or self._is_changed or self._sound or self._phrases
                )
                if self._is_closed:
                    return
                is_changed, self._is_changed = self._is_changed, False
                wanted = self._wanted
                sound, phrases = [], []
                if not (is_changed and wanted):
                    sound = list(self._sound)
                    self._sound.clear()
                    phrases = list(self._phrases)
                    self._phrases.clear()
            if is_changed and wanted:
                self._safely(self._prepare, *wanted)
                self._was_busy = True
                continue  # with the sound that came meanwhile
            if sound:
                self._safely(self._convert, np.concatenate(sound))
                self._was_busy = False
            for file, result in phrases:
                self._try(file, result)

    def _safely(self, action: Callable[..., None], *arguments: Any) -> None:
        try:
            action(*arguments)
        except Stopped:
            log.info("interrupted")
        except (_Failure, DownloadError) as error:
            log.warning("%s", error)
            self._fail(str(error))
        except Exception as error:
            log.exception("the voice changer failed")
            self._fail(f"The voice changer does not work: {error}")

    def _fail(self, text: str) -> None:
        self._stop_stream()
        self._show("failed", message=text)

    def _show(self, state: str, name: str = "", **more: Any) -> None:
        name = name or self._name
        title = self._titles.get(name, "")
        self._tell({"type": "state", "state": state, "model": name, "title": title, **more})

    def _is_stopped(self) -> bool:
        with self._condition:
            return self._is_closed or self._is_changed

    # --- Getting ready

    def _prepare(self, wanted: str, sample: str) -> None:
        if not self._models or self._runtime is None:
            raise _Failure("The voice changer is not available on this system yet.")
        name = self._choose(wanted)
        if name not in self._models:
            others = " or ".join(info.title for info in self._models.values())
            raise _Failure(f"{self._titles[name]} is not available on this system. Use {others}.")
        if name != self._name:
            self._unload()
        if not self._get_files(name):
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

    def _get_files(self, name: str) -> bool:
        assert self._runtime
        missing = self._store.missing([self._runtime, *self._models[name].files])
        if not missing:
            return True
        total = sum(file.size for file in missing)
        self._stop_stream()
        with self._condition:
            is_agreed = name in self._agreed
        if not is_agreed:
            self._show("consent", name, bytes=total)
            return False
        told_at = 0.0

        def progress(done: int) -> None:
            nonlocal told_at
            if time.monotonic() - told_at >= PROGRESS_EVERY_S:
                told_at = time.monotonic()
                self._show("downloading", name, bytes=total, done=done)

        progress(0)
        self._name = name  # for the error
        self._store.fetch(missing, progress, self._is_stopped)
        return True

    def _load_model(self, name: str) -> None:
        assert self._runtime
        self._name = name
        info = self._models[name]
        try:
            self._model = info.load(self._load(self._store, self._runtime), self._store.folder)
        except NoGpuError as error:
            log.warning("%s: %s", info.title, error)
            raise _Failure(NO_GPU.format(title=info.title)) from error

    def _load_of(self) -> float:
        """The part of the real time that the model takes."""
        assert self._model
        times = [self._model.time_step() for _ in range(WARM_UP + STEPS)][WARM_UP:]
        load = float(np.median(times)) / self._model.step_s
        log.info("%s takes %.0f%% of the real time", self._titles[self._name], load * 100)
        return load

    def _is_fast(self, name: str) -> bool:
        self._show("loading", name)
        try:
            if self._model is None:
                self._load_model(name)
            return self._load_of() <= FAST_ENOUGH
        except _Failure:
            return False

    def _check_speed(self, name: str) -> None:
        if self._load_of() > SLOWEST:
            self._unload()
            self._name = name
            raise _Failure(TOO_SLOW.format(title=self._titles[name]))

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
        was_learning = self._stream.conversion.is_learning
        for start in range(0, len(sound), PART):
            result = self._stream.convert(sound[start : start + PART])
            if len(result):
                self._give(result)
        if was_learning and not self._stream.conversion.is_learning:
            self._show_working()

    def _note_late(self) -> None:
        now = time.monotonic()
        self._late.append(now)
        while now - self._late[0] > LATE_WINDOW_S:
            self._late.popleft()
        log.warning("the voice was too late, a part of it is lost")
        if len(self._late) >= MOST_LATE_TIMES:
            raise _Failure(TOO_SLOW.format(title=self._titles[self._name]))

    def _try(self, file: str, result: str) -> None:
        error = ""
        try:
            self._convert_phrase(Path(file), Path(result))
        except (SampleError, _Failure) as problem:
            error = str(problem)
        except Exception as problem:
            log.exception("cannot convert a phrase")
            error = f"The phrase cannot be converted: {problem}"
        self._was_busy = True
        self._tell({"type": "converted", "file": file, "result": result, "error": error})

    def _convert_phrase(self, file: Path, result: Path) -> None:
        if self._model is None or self._stream is None:
            raise _Failure("The voice changer is not ready.")
        phrase = read(file, RATE)
        if not find_speech(phrase, RATE).any():
            raise _Failure("No speech was heard.")
        conversion = self._model.open()
        conversion.set_voice(self._voice)
        conversion.learn(read(file, self._model.rate))
        stream = Stream(self._model, conversion)
        parts = [np.zeros(0, np.float32)]
        rest = np.concatenate((phrase, np.zeros(2 * RATE, np.float32)))  # pushes the end out
        for start in range(0, len(rest), PART):
            parts.append(stream.convert(rest[start : start + PART]))
        converted = np.concatenate(parts)[: len(phrase)]
        with wave.open(str(result), "wb") as output:
            output.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
            output.writeframes((np.clip(converted, -1, 1) * 32767).astype("<i2").tobytes())
