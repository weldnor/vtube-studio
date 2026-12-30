from pathlib import Path
from typing import Any

import numpy as np
import pytest
from vtube_voice import openvoice
from vtube_voice.meanvc2 import MeanVC2Conversion
from vtube_voice.model import RATE, Stream
from vtube_voice.openvoice import OpenVoiceConversion
from vtube_voice.resample import Resampler, Samples
from vtube_voice.speech import MOST_S, SampleError, find_speech, read, read_sample

from conftest import Say, WriteWav


@pytest.mark.parametrize(
    ("source", "target"), [(48_000, 22_050), (22_050, 48_000), (48_000, 16_000), (16_000, 48_000)]
)
def test_resampling_in_parts(source: int, target: int) -> None:
    tone = np.sin(2 * np.pi * 1000 * np.arange(source) / source).astype(np.float32)
    whole = Resampler(source, target).convert(tone)
    in_parts = Resampler(source, target)
    cuts = np.sort(np.random.default_rng(0).integers(0, source, 50))
    parts = [in_parts.convert(part) for part in np.split(tone, cuts)]
    assert np.array_equal(np.concatenate(parts), whole)
    assert target - 100 < len(whole) <= target
    expected = np.sin(2 * np.pi * 1000 * np.arange(len(whole)) / target)
    assert np.abs(whole - expected)[200:].max() < 0.001


def test_only_speech_is_counted(say: Say) -> None:
    rate = 16_000
    assert find_speech(say(6, rate), rate).sum() / rate == pytest.approx(6, abs=1.3)
    long_pauses = say(6, rate, pause_s=3.0)
    assert find_speech(long_pauses, rate).sum() / rate == pytest.approx(6, abs=1.3)
    noise = np.random.default_rng(0).normal(0, 0.05, 10 * rate).astype(np.float32)
    assert not find_speech(noise, rate).any()
    assert not find_speech(np.zeros(rate, np.float32), rate).any()
    knock = noise * 0.01
    knock[rate : rate + 1600] = 0.5
    assert not find_speech(knock, rate).any()


@pytest.mark.parametrize("rate", [16_000, 22_050])  # of the two models
class TestSample:
    def test_good(self, rate: int, say: Say, write_wav: WriteWav, tmp_path: Path) -> None:
        speech, seconds = read_sample(write_wav(tmp_path / "a.wav", say(12, 44_100), 44_100), rate)
        assert seconds == pytest.approx(12, abs=2.5)
        assert len(speech) == pytest.approx(seconds * rate, abs=1)

    def test_long(self, rate: int, say: Say, write_wav: WriteWav, tmp_path: Path) -> None:
        speech, seconds = read_sample(write_wav(tmp_path / "a.wav", say(40, 16_000), 16_000), rate)
        assert seconds > MOST_S
        assert len(speech) == MOST_S * rate

    def test_short(self, rate: int, say: Say, write_wav: WriteWav, tmp_path: Path) -> None:
        with pytest.raises(SampleError, match=r"has [23] s of speech.*At least 5 s"):
            read_sample(write_wav(tmp_path / "a.wav", say(2, 48_000), 48_000), rate)

    def test_silent(self, rate: int, write_wav: WriteWav, tmp_path: Path) -> None:
        silence = np.zeros(48_000 * 10, np.float32)
        with pytest.raises(SampleError, match="no speech"):
            read_sample(write_wav(tmp_path / "a.wav", silence, 48_000), rate)

    def test_not_a_sound(self, rate: int, tmp_path: Path) -> None:
        with pytest.raises(SampleError, match="was not found"):
            read_sample(tmp_path / "missing.wav", rate)
        (tmp_path / "text.mp3").write_text("hello")
        with pytest.raises(SampleError, match="cannot be read"):
            read_sample(tmp_path / "text.mp3", rate)


SOUNDS = Path(__file__).resolve().parents[4] / "godot" / "tests" / "sounds"


@pytest.mark.parametrize("name", ["beep.mp3", "beep.ogg"])
def test_formats_of_a_sound_file(name: str) -> None:
    sound = read(SOUNDS / name, 16_000)
    assert len(sound) > 1000
    assert np.abs(sound).max() > 0.01


class Louder:
    """Instead of the networks of OpenVoice V2: ten times louder."""

    rate = openvoice.RATE
    step_s = openvoice.NEW * openvoice.HOP / openvoice.RATE

    def __init__(self) -> None:
        self.learnt_from: list[int] = []
        self.voices: list[float] = []
        self.steps = 0

    def describe(self, speech: Samples) -> Samples:
        self.learnt_from.append(len(speech))
        return np.zeros((1, 256, 1), np.float32)

    def run(self, frames: Samples, user: Samples, voice: Samples) -> Samples:
        assert frames.shape == (openvoice.ALL, openvoice.BINS)
        self.steps += 1
        self.voices.append(float(voice[0, 0, 0]))
        return np.repeat(frames.sum(axis=1), openvoice.HOP)


def test_openvoice_is_silent_until_the_voice_is_learnt(say: Say) -> None:
    model: Any = Louder()
    conversion = OpenVoiceConversion(model)
    conversion.set_voice(np.ones((1, 256, 1), np.float32))
    stream = Stream(model, conversion)
    room = np.random.default_rng(0).normal(0, 0.001, 3 * RATE).astype(np.float32)
    voice = np.concatenate((room, say(12, RATE)))
    heard: list[Samples] = []
    silent_s = 0.0
    for start in range(0, len(voice), 480):
        was_learning = conversion.is_learning
        part = stream.convert(voice[start : start + 480])
        if was_learning and conversion.is_learning:
            assert not part.any(), "nobody hears the real voice"
            silent_s = start / RATE
        heard.append(part)
    assert 3 + openvoice.LEARN_S[0] < silent_s < 3 + openvoice.LEARN_S[0] + 2
    assert np.concatenate(heard).any()
    assert len(np.concatenate(heard)) + stream.waiting == len(voice)
    # The noise of the room taught it nothing.
    needed = [seconds * openvoice.RATE for seconds in openvoice.LEARN_S]
    assert len(model.learnt_from) == len(needed)
    assert all(got >= least for got, least in zip(model.learnt_from, needed, strict=True))


def test_openvoice_with_less_strength_is_between_the_voices(say: Say) -> None:
    model: Any = Louder()  # the voice of the user is 0
    conversion = OpenVoiceConversion(model)
    conversion.set_voice(np.full((1, 256, 1), 2.0, np.float32))
    conversion.learn(say(6, openvoice.RATE))
    for strength in (1.0, 0.5, 0.0):
        conversion.strength = strength
        conversion.convert(say(1, openvoice.RATE))
        assert model.voices[-1] == pytest.approx(2.0 * strength)


def test_openvoice_keeps_the_time(say: Say) -> None:
    model: Any = Louder()
    conversion = OpenVoiceConversion(model)
    conversion.set_voice(np.ones((1, 256, 1), np.float32))
    conversion.learn(say(6, openvoice.RATE))
    assert not conversion.is_learning
    click = np.zeros(3 * RATE, np.float32)
    click[RATE : RATE + 480] = 0.5
    result = Stream(model, conversion).convert(click)
    loud = np.flatnonzero(result > result.max() / 2)
    assert loud.mean() / RATE == pytest.approx(1.005, abs=0.02)


def test_meanvc2_stretches_from_the_first_to_the_last() -> None:
    content = np.array([[0.0], [1.0], [2.0]], np.float32)
    assert MeanVC2Conversion._stretch(content, 5)[:, 0].tolist() == [0.0, 0.5, 1.0, 1.5, 2.0]
