import numpy as np
import pytest
from vtube_voice.clean import MOST_GAIN_DB, VOICE_DB, Cleaner
from vtube_voice.model import RATE
from vtube_voice.resample import Samples

from conftest import Say

LATE = RATE // 5  # of a model


def through(cleaner: Cleaner, sound: Samples, part: int = 480) -> Samples:
    """A model that changes nothing, but is late."""
    waiting = np.zeros(0, np.float32)
    result = []
    for start in range(0, len(sound), part):
        waiting = np.concatenate((waiting, cleaner.prepare(sound[start : start + part])))
        ready = max(0, len(waiting) - LATE)
        result.append(cleaner.finish(waiting[:ready]))
        waiting = waiting[ready:]
    return np.concatenate(result)


def loudness(sound: Samples) -> float:
    return float(20 * np.log10(np.sqrt(np.mean(np.square(sound))) + 1e-9))


def test_pauses_are_silent_and_words_are_whole(say: Say) -> None:
    sound = say(12, RATE, pause_s=1.0, noise=0.003)
    result = through(Cleaner(RATE), sound)
    word = 2 * RATE  # with its pause
    for start in range(3 * word, 11 * word, word):
        ends = result[start + int(1.3 * RATE) : start + int(1.85 * RATE)]
        assert not ends.any()
        ratio = result[start : start + RATE] / sound[start : start + RATE]
        assert np.median(ratio[:960]) == pytest.approx(np.median(ratio), rel=0.1)
        assert np.median(ratio[-960:]) == pytest.approx(np.median(ratio), rel=0.1)


def test_a_long_pause_stays_silent(say: Say) -> None:
    room = np.random.default_rng(1).normal(0, 0.003, 30 * RATE).astype(np.float32)
    result = through(Cleaner(RATE), np.concatenate((say(6, RATE, noise=0.003), room, room[:RATE])))
    assert not result[int(9.5 * RATE) :].any()


def test_nothing_is_lost_before_a_voice_is_known() -> None:
    noise = np.random.default_rng(0).normal(0, 0.05, 5 * RATE).astype(np.float32)
    result = through(Cleaner(RATE), noise)
    assert np.array_equal(result[960:], noise[960 : len(result)])


def test_speech_without_pauses_is_not_noise() -> None:
    t = np.arange(20 * RATE) / RATE
    voice = 0.2 * np.sin(2 * np.pi * 170 * t) * (0.6 + 0.4 * np.sin(2 * np.pi * 4 * t))
    sound = np.concatenate((np.zeros(2 * RATE), voice)).astype(np.float32)
    result = through(Cleaner(RATE), sound)
    frames = result[3 * RATE : 21 * RATE].reshape(-1, 960)
    assert (np.abs(frames).max(axis=1) > 0.01).all()


@pytest.mark.parametrize("volume", [0.1, 1.0, 4.0])
def test_quiet_and_loud_voices_become_the_same(say: Say, volume: float) -> None:
    cleaner = Cleaner(RATE)
    result = cleaner.prepare(say(12, RATE) * np.float32(volume))
    word = result[-round(1.4 * RATE) : -round(0.4 * RATE)]
    assert loudness(word) == pytest.approx(VOICE_DB, abs=4)


def test_the_gain_has_a_limit(say: Say) -> None:
    sound = say(12, RATE, noise=0.0) * np.float32(0.01)
    result = Cleaner(RATE).prepare(sound)
    assert loudness(result[-2 * RATE :]) - loudness(sound[-2 * RATE :]) <= MOST_GAIN_DB + 0.1


def test_a_phrase_is_even_from_its_first_word(say: Say) -> None:
    phrase = say(4, RATE) * np.float32(0.1)
    cleaner = Cleaner(RATE)
    cleaner.listen(phrase)
    result = cleaner.prepare(phrase)
    first, last = result[:RATE], result[-round(1.4 * RATE) : -round(0.4 * RATE)]
    assert loudness(first) == pytest.approx(loudness(last), abs=0.5)


def test_parts_do_not_matter(say: Say) -> None:
    sound = say(6, RATE)
    small, big = (through(Cleaner(RATE), sound, part) for part in (333, 480))
    count = min(len(small), len(big))
    assert np.allclose(small[:count], big[:count], atol=1e-6)
