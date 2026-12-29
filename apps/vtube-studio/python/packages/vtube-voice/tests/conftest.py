import wave
from collections.abc import Callable
from pathlib import Path

import numpy as np
import pytest
from vtube_voice.resample import Samples

Say = Callable[..., Samples]
WriteWav = Callable[[Path, Samples, int], Path]


@pytest.fixture
def say() -> Say:
    """Something that is as loud and as quiet as speech: words of a second with pauses of 0.4 s."""

    def make(seconds: float, rate: int, pause_s: float = 0.4, noise: float = 0.0005) -> Samples:
        random = np.random.default_rng(0)
        parts = []
        left = seconds
        while left > 0:
            t = np.arange(round(min(left, 1.0) * rate)) / rate
            word = 0.2 * np.sin(2 * np.pi * 170 * t) * (0.6 + 0.4 * np.sin(2 * np.pi * 4 * t))
            parts += [word, np.zeros(round(pause_s * rate))]
            left -= 1.0
        sound = np.concatenate(parts)
        result: Samples = (sound + random.normal(0, noise, len(sound))).astype(np.float32)
        return result

    return make


@pytest.fixture
def write_wav() -> WriteWav:
    def write(path: Path, samples: Samples, rate: int) -> Path:
        with wave.open(str(path), "wb") as file:
            file.setparams((1, 2, rate, 0, "NONE", ""))
            file.writeframes((samples * 32767).astype("<i2").tobytes())
        return path

    return write
