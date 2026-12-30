import threading
import time
from collections.abc import Callable, Iterator
from pathlib import Path
from typing import Any

import numpy as np
import pytest
from vtube_voice import noise as noise_module
from vtube_voice.denoise import LATE, RATE, Spectrum, State
from vtube_voice.files import DPDFNET, DownloadError, File, Store
from vtube_voice.noise import MODEL, NoiseEngine
from vtube_voice.resample import Samples

RUNTIME = File("runtime", "https://example.com/runtime", 25, "")


class FakeNetwork:
    """Hears no speech at all."""

    step_s = 0.01

    def __init__(self) -> None:
        self.load = 0.2
        self.slowness = 0.0
        self.error = ""

    def begin(self) -> State:
        return np.zeros(1, np.float32)

    def run(self, spectrum: Spectrum, state: State) -> tuple[Spectrum, State]:
        if self.error:
            raise RuntimeError(self.error)
        time.sleep(self.slowness)
        return spectrum * 0, state

    def time_step(self) -> float:
        return self.load * self.step_s


class FakeStore(Store):
    def __init__(self, folder: Path) -> None:
        super().__init__(folder)
        self.here: set[str] = set()
        self.error = ""

    def missing(self, files: Any) -> list[File]:
        return [file for file in files if file.path not in self.here]

    def fetch(self, files: Any, progress: Any, is_stopped: Any) -> None:
        if self.error:
            raise DownloadError(self.error)
        self.here |= {file.path for file in files}


class Setup:
    def __init__(self, folder: Path) -> None:
        self.store = FakeStore(folder)
        self.network = FakeNetwork()
        self.system = "win32"
        self.messages: list[dict[str, Any]] = []
        self.sound: list[Samples] = []
        self.arrived = threading.Condition()
        self.engine: NoiseEngine | None = None
        self.loaded = 0

    def start(self) -> NoiseEngine:
        self.engine = NoiseEngine(
            lambda message: self._add(self.messages, message),
            lambda samples: self._add(self.sound, samples),
            self.store,
            RUNTIME,
            lambda _store, _file: None,
            self._make,
            self.system,
        )
        return self.engine

    def ready(self) -> NoiseEngine:
        self.store.here |= {RUNTIME.path, DPDFNET.path}
        engine = self.start()
        engine.configure()
        self.state("working")
        return engine

    def _make(self, _runtime: Any, _path: Path) -> FakeNetwork:
        self.loaded += 1
        return self.network

    def _add(self, items: list[Any], item: Any) -> None:
        with self.arrived:
            items.append(item)
            self.arrived.notify_all()

    def until(self, is_done: Callable[[], bool]) -> None:
        with self.arrived:
            assert self.arrived.wait_for(is_done, 5), self.messages

    def state(self, name: str) -> dict[str, Any]:
        self.until(lambda: bool(self.messages) and self.messages[-1]["state"] == name)
        return self.messages[-1]

    def heard(self, count: int) -> Samples:
        self.until(lambda: sum(map(len, self.sound)) >= count)
        return np.concatenate(self.sound)


@pytest.fixture
def setup(tmp_path: Path) -> Iterator[Setup]:
    result = Setup(tmp_path)
    yield result
    if result.engine:
        result.engine.close()


def ones(count: int) -> Samples:
    return np.ones(count, np.float32)


def test_consent_comes_first(setup: Setup) -> None:
    engine = setup.start()
    engine.configure()
    asked = setup.state("consent")
    assert (asked["model"], asked["title"]) == (MODEL, "DPDFNet")
    assert asked["bytes"] == DPDFNET.size + RUNTIME.size
    engine.write(ones(1000))
    assert setup.heard(1000).tolist() == [1.0] * 1000, "unchanged"
    assert setup.store.here == set()
    engine.agree(MODEL)
    setup.state("working")
    states = [message["state"] for message in setup.messages]
    assert states == ["consent", "downloading", "loading", "working"]


def test_the_runtime_of_the_voice_changer_is_used(setup: Setup) -> None:
    setup.store.here.add(RUNTIME.path)
    setup.start().configure()
    assert setup.state("consent")["bytes"] == DPDFNET.size


def test_a_failed_download_is_told_and_repeated(setup: Setup) -> None:
    setup.store.error = "The downloaded file is damaged."
    engine = setup.start()
    engine.configure()
    setup.state("consent")
    engine.agree(MODEL)
    assert setup.state("failed")["message"] == setup.store.error
    setup.store.error = ""
    engine.retry()
    setup.state("working")


def test_the_noise_is_removed_as_much_as_wanted(setup: Setup) -> None:
    engine = setup.ready()
    engine.write(ones(9600))
    assert not setup.heard(9600 - LATE).any()
    engine.set_amount(0.75)
    engine.write(ones(9600))
    assert setup.heard(19_200 - LATE)[-1] == pytest.approx(0.25)
    assert setup.loaded == 1
    for wrong in (-0.1, 1.1, "1", None, True, float("nan")):
        with pytest.raises(ValueError, match="amount"):
            engine.set_amount(wrong)


def test_an_amount_from_before_the_start(setup: Setup) -> None:
    setup.store.here |= {RUNTIME.path, DPDFNET.path}
    engine = setup.start()
    engine.set_amount(0.0)
    engine.configure()
    setup.state("working")
    engine.write(ones(9600))
    assert setup.heard(9600 - LATE).tolist() == [1.0] * (9600 - LATE), "without a ramp"


def test_a_failure_gives_the_sound_back(setup: Setup) -> None:
    engine = setup.ready()
    engine.write(ones(4800))
    setup.heard(4800 - LATE)
    setup.network.error = "broken"
    engine.write(ones(4800))
    assert setup.state("failed")["message"] == "Noise removal does not work: broken"
    engine.write(ones(4800))
    result = setup.heard(3 * 4800)
    assert len(result) == 3 * 4800
    assert result[4800 - LATE :].tolist() == [1.0] * (2 * 4800 + LATE)
    setup.network.error = ""
    engine.retry()
    setup.state("working")


def test_a_computer_that_is_too_slow(setup: Setup) -> None:
    setup.network.load = 1.5
    setup.store.here |= {RUNTIME.path, DPDFNET.path}
    engine = setup.start()
    engine.configure()
    assert setup.state("failed")["message"] == "This computer is too slow for DPDFNet."
    engine.write(ones(1000))
    assert setup.heard(1000).tolist() == [1.0] * 1000


def test_a_computer_that_gets_too_slow(setup: Setup, monkeypatch: pytest.MonkeyPatch) -> None:
    engine = setup.ready()
    monkeypatch.setattr(noise_module, "MOST_LATE_S", 0.03)
    setup.network.slowness = 0.03
    written = 0
    while setup.messages[-1]["state"] == "working" and written < RATE * 10:
        engine.write(ones(480))
        written += 480
        time.sleep(0.002)
    assert "too slow" in setup.state("failed")["message"]
    assert len(setup.heard(written)) == written


def test_linux(setup: Setup) -> None:
    setup.system = "linux"
    setup.ready()


def test_other_systems(setup: Setup) -> None:
    setup.system = "darwin"
    setup.start().configure()
    message = setup.state("failed")["message"]
    assert message == "Noise removal is not available on this system yet."
