from pathlib import Path
from typing import Any, ClassVar

import numpy as np
import pytest
from vtube_voice.denoise import AHEAD, HOP, LATE, RATE, Denoiser, DPDFNet, Spectrum, State
from vtube_voice.resample import Samples


class FakeNetwork:
    """Makes the sound `volume` times as loud and is as late as the real one."""

    def __init__(self, volume: float = 1.0) -> None:
        self.volume = volume

    def begin(self) -> State:
        return np.zeros((AHEAD // HOP, HOP + 1), np.complex64)  # type: ignore[return-value]

    def run(self, spectrum: Spectrum, state: State) -> tuple[Spectrum, State]:
        waiting = np.concatenate((state, spectrum[None]))
        return waiting[0] * self.volume, waiting[1:]


def through(denoiser: Denoiser, sound: Samples, size: int) -> Samples:
    parts = []
    given = 0
    for start in range(0, len(sound), size):
        block = sound[start : start + size]
        parts.append(denoiser.convert(block))
        given += len(parts[-1])
        assert denoiser.waiting == start + len(block) - given
        assert denoiser.waiting < LATE + HOP
    return np.concatenate(parts)


def noise(count: int) -> Samples:
    return np.random.default_rng(0).uniform(-0.5, 0.5, count).astype(np.float32)


@pytest.mark.parametrize("size", [1, 333, 480, 512, 4800, 24_000])
def test_every_sample_comes_once_and_in_order(size: int) -> None:
    sound = noise(5760 if size == 1 else 48_000)
    result = through(Denoiser(FakeNetwork()), sound, size)
    assert len(result) == len(sound) - LATE
    assert np.allclose(result, sound[: len(result)], atol=1e-5)


def test_nothing_removed_is_the_same_sound_50_ms_later() -> None:
    assert LATE == RATE * 50 // 1000
    denoiser = Denoiser(FakeNetwork(volume=0.0), 0.0)
    sound = noise(48_000)
    result = through(denoiser, sound, 480)
    assert np.array_equal(result, sound[: len(sound) - LATE])


def test_a_part_removed() -> None:
    denoiser = Denoiser(FakeNetwork(volume=0.0), 0.75)
    sound = noise(48_000)
    result = through(denoiser, sound, 480)
    assert np.allclose(result, sound[: len(result)] * 0.25, atol=1e-5)


def test_a_change_of_the_amount_makes_no_jump() -> None:
    denoiser = Denoiser(FakeNetwork(volume=0.0))
    ones = np.ones(4800, np.float32)
    parts = [denoiser.convert(ones)]
    for amount in (0.0, 1.0, 0.4):
        denoiser.amount = amount
        parts.append(denoiser.convert(ones))
        assert parts[-1][-1] == pytest.approx(1 - amount)
    assert np.abs(np.diff(np.concatenate(parts))).max() < 0.0011


def test_a_restart_forgets_the_sound() -> None:
    denoiser = Denoiser(FakeNetwork())
    given = denoiser.convert(noise(5000))
    assert np.array_equal(denoiser.restart(), noise(5000)[len(given) :]), "it comes back"
    assert denoiser.waiting == 0
    sound = noise(9600)
    assert np.allclose(through(denoiser, sound, 480), sound[:-LATE], atol=1e-5)


def test_the_memory_of_the_network_begins_with_the_numbers_of_the_file() -> None:
    class FakeRuntime:
        """Stands for the module, its options and its session."""

        custom_metadata_map: ClassVar = {
            "state_size": "6",
            "erb_norm_state_size": "2",
            "erb_norm_init": "-1.5,-2",
            "spec_norm_state_size": "3",
            "spec_norm_init": "1,2,3",
        }

        def SessionOptions(self) -> Any:
            return self

        def InferenceSession(self, path: str, _options: Any, providers: list[str]) -> Any:
            assert (path, providers) == ("model.onnx", ["CPUExecutionProvider"])
            return self

        def get_modelmeta(self) -> Any:
            return self

        def run(self, _names: None, feed: dict[str, Any]) -> tuple[Any, Any]:
            return feed["spec"] * 2, feed["state_in"] + 1

    network = DPDFNet(FakeRuntime(), Path("model.onnx"))
    assert network.begin().tolist() == [-1.5, -2, 1, 2, 3, 0]
    spectrum = (noise(481) + 1j * noise(481)[::-1]).astype(np.complex64)
    clean, state = network.run(spectrum, network.begin())
    assert np.array_equal(clean, spectrum * 2)
    assert state.tolist() == [-0.5, -1, 2, 3, 4, 1]
