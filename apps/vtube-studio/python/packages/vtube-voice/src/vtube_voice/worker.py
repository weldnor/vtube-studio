"""What the engines share: a thread that gets a model ready and converts the sound."""

from __future__ import annotations

import importlib
import logging
import sys
import threading
import time
from abc import ABC, abstractmethod
from collections import deque
from collections.abc import Callable, Mapping, Sequence
from typing import Any

import numpy as np

from .files import DownloadError, File, Stopped, Store, runtime_file
from .resample import Samples

log = logging.getLogger("vtube.voice")

RUNTIME = runtime_file()

STEPS = 12
WARM_UP = 3
SLOWEST = 0.9  # part of the real time that a model may take
# Sound that waits longer than this is given up, or the voice would stay late for good.
MOST_LATE_S = 1.0
# So many times in this time, and the computer is too slow.
MOST_LATE_TIMES = 3
LATE_WINDOW_S = 30.0
PROGRESS_EVERY_S = 0.2

TOO_SLOW = "This computer is too slow for {title}."

Tell = Callable[[dict[str, Any]], None]
Give = Callable[[Samples], None]


class Failure(Exception):
    """The text is shown to the user."""


def load_runtime(store: Store, file: File) -> Any:
    folder = str(store.path(file))
    if folder not in sys.path:
        sys.path.append(folder)
    importlib.invalidate_caches()
    return importlib.import_module("onnxruntime")


class Worker(ABC):
    """`tell` gets the messages for Godot, `give` the converted sound. Exactly as many samples go out as
    came in. A subclass calls `_begin` when it is ready for its thread."""

    what: str  # the node, for the texts

    def __init__(
        self,
        tell: Tell,
        give: Give,
        store: Store,
        titles: Mapping[str, str],
        runtime: File | None,
    ) -> None:
        self._tell = tell
        self._give = give
        self._store = store
        self._titles = titles  # of the models
        self._runtime = runtime
        # Shared with the callers, guarded by the condition.
        self._condition = threading.Condition()
        self._is_closed = False
        self._is_changed = False
        self._wanted: tuple[str, ...] | None = None  # what `_prepare` gets
        self._agreed: set[str] = set()
        self._sound: deque[Samples] = deque()
        self._tasks: deque[Callable[[], None]] = deque()
        # Used only by the thread.
        self._name = ""  # of the model that is loaded
        self._late: deque[float] = deque()
        self._was_busy = False  # with something else, so the sound had to wait
        self._thread = threading.Thread(target=self._run, name="voice", daemon=True)

    def _begin(self) -> None:
        self._thread.start()

    @abstractmethod
    def _prepare(self, *wanted: str) -> None:
        """Gets everything ready for the sound, and tells the state."""

    @abstractmethod
    def _convert(self, sound: Samples) -> None: ...

    @abstractmethod
    def _stop_stream(self) -> None:
        """Gives something for the sound that is on the way."""

    # --- For the server

    def agree(self, model: object) -> None:
        """The user lets the files of this model be downloaded."""
        self._change(lambda: self._agreed.add(str(model)))

    def retry(self) -> None:
        self._change(lambda: None)

    def write(self, samples: Samples) -> None:
        with self._condition:
            self._sound.append(samples)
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
                    lambda: self._is_closed or self._is_changed or self._sound or self._tasks
                )
                if self._is_closed:
                    return
                is_changed, self._is_changed = self._is_changed, False
                wanted = self._wanted if is_changed else None
                sound, tasks = [], []
                if wanted is None:
                    sound = list(self._sound)
                    self._sound.clear()
                    tasks = list(self._tasks)
                    self._tasks.clear()
            if wanted is not None:
                self._safely(self._prepare, *wanted)
                self._was_busy = True
                continue  # with the sound that came meanwhile
            if sound:
                self._safely(self._convert, np.concatenate(sound))
                self._was_busy = False
            for task in tasks:
                task()

    def _safely(self, action: Callable[..., None], *arguments: Any) -> None:
        try:
            action(*arguments)
        except Stopped:
            log.info("interrupted")
        except (Failure, DownloadError) as error:
            log.warning("%s", error)
            self._fail(str(error))
        except Exception as error:
            log.exception("%s failed", self.what)
            self._fail(f"{self.what} does not work: {error}")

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

    def _get_files(self, name: str, files: Sequence[File]) -> bool:
        """Whether the runtime and the files of the model are here. Downloads them if the user agreed."""
        assert self._runtime
        missing = self._store.missing([self._runtime, *files])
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

    def _part_of_real_time(self, time_step: Callable[[], float], step_s: float) -> float:
        """How much of the real time the model takes."""
        times = [time_step() for _ in range(WARM_UP + STEPS)][WARM_UP:]
        load = float(np.median(times)) / step_s
        log.info("%s takes %.0f%% of the real time", self._titles[self._name], load * 100)
        return load

    def _not_here(self) -> Failure:
        return Failure(f"{self.what} is not available on this system yet.")

    def _too_slow(self) -> Failure:
        return Failure(TOO_SLOW.format(title=self._titles[self._name]))

    def _note_late(self) -> None:
        now = time.monotonic()
        self._late.append(now)
        while now - self._late[0] > LATE_WINDOW_S:
            self._late.popleft()
        log.warning("the voice was too late, a part of it is lost")
        if len(self._late) >= MOST_LATE_TIMES:
            raise self._too_slow()
