import shutil
import threading
import time
from collections.abc import Callable, Iterator
from pathlib import Path
from typing import Any

import numpy as np
import pytest
from vtube_voice import engine as engine_module
from vtube_voice.engine import AUTO, Engine
from vtube_voice.files import DownloadError, File, Store
from vtube_voice.model import CPU_MODEL, GPU_MODEL, RATE, Info, NoGpuError
from vtube_voice.resample import Samples
from vtube_voice.speech import read

from conftest import Say, WriteWav


class FakeConversion:
    """The same sound upside down, in parts of `size`."""

    def __init__(self, model: "FakeModel") -> None:
        self.model = model
        self.voice: Any = None
        self.strength = 1.0
        model.opened.append(self)
        self.is_learning = model.learns
        self.rest: Samples = np.zeros(0, np.float32)

    def set_voice(self, voice: Any) -> None:
        self.voice = voice

    def learn(self, samples: Samples) -> None:
        self.is_learning = False

    def restart(self) -> None:
        self.rest = np.zeros(0, np.float32)

    def convert(self, samples: Samples) -> Samples:
        time.sleep(len(samples) / RATE * self.model.slowness)
        self.is_learning = self.is_learning and self.model.learns
        self.rest = np.concatenate((self.rest, samples))
        count = len(self.rest) // 1000 * 1000
        result, self.rest = -self.rest[:count], self.rest[count:]
        return result


class FakeModel:
    rate = RATE
    step_s = 0.1

    def __init__(self, load: float) -> None:
        self.load = load
        self.slowness = 0.0
        self.learns = False
        self.described: list[int] = []
        self.opened: list[FakeConversion] = []

    def time_step(self) -> float:
        return self.load * self.step_s

    def describe(self, speech: Samples) -> Any:
        self.described.append(len(speech))
        return np.array([len(speech)], np.float32)

    def open(self) -> FakeConversion:
        return FakeConversion(self)


class FakeStore(Store):
    """Downloads nothing, but remembers what it was asked for."""

    def __init__(self, folder: Path) -> None:
        super().__init__(folder)
        self.here: set[str] = set()
        self.error = ""

    def missing(self, files: Any) -> list[File]:
        return [file for file in files if file.path not in self.here]

    def fetch(self, files: Any, progress: Any, is_stopped: Any) -> None:
        if self.error:
            raise DownloadError(self.error)
        for file in self.missing(files):
            self.here.add(file.path)


def a_file(name: str, size: int) -> File:
    return File(name, "https://example.com/" + name, size, "")


class Setup:
    def __init__(self, folder: Path) -> None:
        self.store = FakeStore(folder)
        self.gpu: FakeModel | None = FakeModel(0.2)
        self.cpu = FakeModel(0.1)
        self.system = "win32"
        self.messages: list[dict[str, Any]] = []
        self.sound: list[Samples] = []
        self.arrived = threading.Condition()
        self.engine: Engine | None = None
        self.loaded: list[str] = []

    def load_gpu(self, _runtime: Any, _folder: Path) -> FakeModel:
        self.loaded.append(GPU_MODEL)
        if self.gpu is None:
            raise NoGpuError("no GPU")
        return self.gpu

    def load_cpu(self, _runtime: Any, _folder: Path) -> FakeModel:
        self.loaded.append(CPU_MODEL)
        return self.cpu

    def start(self) -> Engine:
        models = {
            GPU_MODEL: Info("Big", [a_file("big", 60)], ("win32",), self.load_gpu, RATE),
            CPU_MODEL: Info(
                "Small", [a_file("small", 400)], ("win32", "linux"), self.load_cpu, RATE
            ),
        }
        self.engine = Engine(
            lambda message: self._add(self.messages, message),
            lambda samples: self._add(self.sound, samples),
            self.store,
            models,
            a_file("runtime", 25),
            lambda _store, _file: None,
            self.system,
        )
        return self.engine

    def _add(self, items: list[Any], item: Any) -> None:
        with self.arrived:
            items.append(item)
            self.arrived.notify_all()

    def until(self, is_done: Callable[[], bool]) -> None:
        with self.arrived:
            assert self.arrived.wait_for(is_done, 5), self.messages

    def state(self, name: str) -> dict[str, Any]:
        """Waits until the last state is this one."""
        self.until(lambda: bool(self.messages) and self.messages[-1].get("state") == name)
        return self.messages[-1]

    def heard(self, count: int) -> Samples:
        self.until(lambda: sum(map(len, self.sound)) >= count)
        return np.concatenate(self.sound)


@pytest.fixture
def setup(tmp_path: Path) -> Iterator[Setup]:
    result = Setup(tmp_path / "data")
    yield result
    if result.engine:
        result.engine.close()


@pytest.fixture
def sample(tmp_path: Path, say: Say, write_wav: WriteWav) -> str:
    return str(write_wav(tmp_path / "voice.wav", say(14, 16_000), 16_000))


def ready(setup: Setup, sample: str, model: str = AUTO) -> Engine:
    setup.store.here |= {"runtime", "big", "small"}
    engine = setup.start()
    engine.configure(model, sample)
    setup.state("learning" if setup.gpu and setup.gpu.learns else "working")
    return engine


def test_every_sample_comes_once_and_in_order(setup: Setup, sample: str) -> None:
    engine = ready(setup, sample)
    sound = np.random.default_rng(0).uniform(-1, 1, 200_000).astype(np.float32)
    for part in np.split(sound, range(441, len(sound), 441)):
        engine.write(part)
        time.sleep(0.0001)
    assert np.array_equal(setup.heard(len(sound)), -sound)


def test_silence_stands_for_what_cannot_be_converted(setup: Setup, sample: str) -> None:
    engine = setup.start()
    engine.write(np.ones(1500, np.float32))
    assert setup.heard(1500).tolist() == [0.0] * 1500
    setup.store.here |= {"runtime", "big"}
    engine.configure(AUTO, sample)
    setup.state("working")
    engine.write(np.ones(1500, np.float32))
    setup.heard(2500)
    engine.configure(AUTO, "")  # 500 samples are on the way
    setup.state("no_sample")
    assert np.concatenate(setup.sound)[1500:].tolist() == [-1.0] * 1000 + [0.0] * 500


def test_consent_comes_first(setup: Setup, sample: str) -> None:
    engine = setup.start()
    engine.configure(AUTO, sample)
    asked = setup.state("consent")
    assert (asked["model"], asked["title"], asked["bytes"]) == (GPU_MODEL, "Big", 85)
    assert setup.store.here == set()
    engine.agree(CPU_MODEL)  # not what was asked
    time.sleep(0.05)
    assert setup.store.here == set()
    engine.agree(GPU_MODEL)
    setup.state("working")
    assert setup.store.here == {"runtime", "big"}
    engine.configure(CPU_MODEL, sample)
    setup.until(lambda: setup.messages[-1]["model"] == CPU_MODEL)
    setup.state("working")  # the user has agreed to this one before


def test_a_failed_download_is_told_and_repeated(setup: Setup, sample: str) -> None:
    setup.store.error = "The downloaded file big is damaged."
    engine = setup.start()
    engine.configure(GPU_MODEL, sample)
    setup.state("consent")
    engine.agree(GPU_MODEL)
    assert setup.state("failed")["message"] == setup.store.error
    setup.store.error = ""
    engine.retry()
    setup.state("working")


def test_automatic_with_a_fast_gpu(setup: Setup, sample: str) -> None:
    engine = ready(setup, sample)
    assert setup.messages[-1]["model"] == GPU_MODEL
    assert setup.gpu
    setup.gpu.load = 0.8  # busy now, but it was fast
    engine.configure(AUTO, sample)
    engine.configure(CPU_MODEL, sample)
    setup.until(lambda: setup.messages[-1]["model"] == CPU_MODEL)
    engine.configure(AUTO, sample)
    setup.until(lambda: setup.messages[-1]["model"] == GPU_MODEL)
    setup.state("working")


@pytest.mark.parametrize("load", [0.7, 5.0, None])
def test_automatic_with_a_slow_or_missing_gpu(
    setup: Setup, sample: str, load: float | None
) -> None:
    setup.gpu = None if load is None else FakeModel(load)
    setup.store.here |= {"runtime", "big"}
    engine = setup.start()
    engine.configure(AUTO, sample)
    asked = setup.state("consent")
    assert (asked["model"], asked["bytes"]) == (CPU_MODEL, 400)
    engine.agree(CPU_MODEL)
    assert setup.state("working")["model"] == CPU_MODEL
    assert setup.loaded == [GPU_MODEL, CPU_MODEL]
    engine.close()
    setup.start().configure(AUTO, sample)  # the next time it knows
    setup.until(lambda: len(setup.loaded) == 3)
    assert setup.loaded[-1] == CPU_MODEL


def test_a_choice_that_cannot_work_is_told(setup: Setup, sample: str) -> None:
    setup.gpu = None
    setup.store.here |= {"runtime", "big", "small"}
    engine = setup.start()
    engine.configure(GPU_MODEL, sample)
    assert "no GPU that can run Big" in setup.state("failed")["message"]
    setup.cpu.load = 2.0
    engine.configure(CPU_MODEL, sample)
    setup.until(lambda: "too slow for Small" in setup.messages[-1].get("message", ""))


def test_other_systems(setup: Setup, sample: str) -> None:
    setup.system = "linux"
    engine = setup.start()
    engine.configure(AUTO, sample)
    assert setup.state("consent")["model"] == CPU_MODEL
    engine.configure(GPU_MODEL, sample)
    assert "not available on this system" in setup.state("failed")["message"]
    engine.close()
    setup.system = "darwin"
    setup.start().configure(AUTO, sample)
    setup.until(lambda: "not available on this system yet" in setup.messages[-1].get("message", ""))


def test_a_slow_model_never_changes_by_itself(
    setup: Setup, sample: str, monkeypatch: pytest.MonkeyPatch
) -> None:
    engine = ready(setup, sample)
    assert setup.gpu
    monkeypatch.setattr(engine_module, "MOST_LATE_S", 0.01)
    setup.gpu.slowness = 3.0
    written = 0
    while setup.messages[-1]["state"] == "working" and written < RATE * 10:
        engine.write(np.ones(960, np.float32))
        written += 960
        time.sleep(0.002)
    assert "too slow for Big" in setup.state("failed")["message"]
    assert len(setup.heard(written)) == written
    assert setup.loaded == [GPU_MODEL]


def test_getting_ready_is_not_slowness(
    setup: Setup, sample: str, monkeypatch: pytest.MonkeyPatch
) -> None:
    engine = ready(setup, sample)
    assert setup.gpu
    monkeypatch.setattr(engine_module, "MOST_LATE_S", 0.01)
    describe = engine._describe

    def slowly(name: str, path: Path) -> Any:
        engine.write(np.ones(9600, np.float32))  # what is said meanwhile
        return describe(name, path)

    monkeypatch.setattr(engine, "_describe", slowly)
    for count in range(1, 6):
        engine.configure(AUTO, sample)
        assert len(setup.heard(9600 * count)) == 9600 * count
    assert setup.messages[-1]["state"] == "working"


def test_learning_ends(setup: Setup, sample: str) -> None:
    assert setup.gpu
    setup.gpu.learns = True
    engine = ready(setup, sample)
    assert engine._conversion
    setup.gpu.learns = False
    engine.write(np.ones(1000, np.float32))
    setup.state("working")


def test_the_voice_of_a_sample_is_kept(
    setup: Setup, sample: str, tmp_path: Path, say: Say, write_wav: WriteWav
) -> None:
    engine = ready(setup, sample)
    assert setup.gpu
    assert not setup.messages[-1]["is_short"]
    copy = tmp_path / "copy.wav"
    shutil.copy(sample, copy)
    engine.configure(AUTO, str(copy))
    engine.configure(AUTO, sample)
    engine.configure(AUTO, "")
    setup.state("no_sample")
    assert len(setup.gpu.described) == 1, "the same recording"
    write_wav(copy, say(7, 16_000), 16_000)  # another voice in the file with this name
    engine.configure(AUTO, str(copy))
    assert setup.state("working")["is_short"]
    assert len(setup.gpu.described) == 2
    engine.configure(CPU_MODEL, str(copy))
    setup.until(lambda: setup.messages[-1]["model"] == CPU_MODEL)
    setup.state("working")
    assert len(setup.cpu.described) == 1, "each model has its own numbers"


@pytest.mark.parametrize("model", [GPU_MODEL, CPU_MODEL])
def test_a_bad_sample_is_told(
    setup: Setup, sample: str, tmp_path: Path, say: Say, write_wav: WriteWav, model: str
) -> None:
    engine = ready(setup, sample, model)
    short = str(write_wav(tmp_path / "short.wav", say(3, 16_000), 16_000))
    engine.configure(model, short)
    assert "At least 5 s are needed" in setup.state("bad_sample")["message"]
    engine.configure(model, sample)
    setup.state("working")
    engine.configure(model, str(tmp_path / "missing.wav"))
    assert "was not found" in setup.state("bad_sample")["message"]


def test_a_phrase_is_converted_alone(
    setup: Setup, sample: str, tmp_path: Path, say: Say, write_wav: WriteWav
) -> None:
    engine = ready(setup, sample)
    phrase = write_wav(tmp_path / "phrase.wav", say(3, RATE), RATE)
    result = tmp_path / "result.wav"
    engine.try_phrase(str(phrase), str(result))
    setup.until(lambda: setup.messages[-1]["type"] == "converted")
    assert setup.messages[-1]["error"] == ""
    before, after = read(phrase, RATE), read(result, RATE)
    word = slice(RATE // 10, RATE * 9 // 10)
    volume = -after[word] @ before[word] / (before[word] @ before[word])
    assert np.abs(volume * before + after)[word].max() < 0.001
    assert setup.sound == [], "nothing goes to the stream"
    silence = write_wav(tmp_path / "silence.wav", np.zeros(RATE, np.float32), RATE)
    engine.try_phrase(str(silence), str(result))
    setup.until(lambda: "No speech" in setup.messages[-1].get("error", ""))


def test_strength_changes_without_loading(setup: Setup, sample: str) -> None:
    engine = ready(setup, sample)
    assert setup.gpu
    engine.set_strength(0.7)
    engine.write(np.ones(1000, np.float32))
    setup.heard(1000)
    assert [conversion.strength for conversion in setup.gpu.opened] == [0.7]
    assert setup.loaded == [GPU_MODEL]
    for wrong in (-0.1, 1.1, "1", None, True, float("nan")):
        with pytest.raises(ValueError, match="strength"):
            engine.set_strength(wrong)


def test_wrong_settings(setup: Setup) -> None:
    engine = setup.start()
    with pytest.raises(ValueError, match="unknown model"):
        engine.configure("rvc", "")
    with pytest.raises(ValueError, match="sample"):
        engine.configure(AUTO, None)
