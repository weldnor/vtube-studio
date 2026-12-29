"""Finds the speech in a sound, and reads the recordings of voices."""

from __future__ import annotations

from pathlib import Path

import av
import av.error
import numpy as np
import numpy.typing as npt

from .resample import Samples

FRAME_S = 0.02
# Between words. Longer silence is a pause.
AROUND_S = 0.1
# The loudness of the speech is the one of its loudest half a second, so a knock is not speech.
LOUD_FRAMES = 25
SPEECH_RANGE_DB = 30.0
OVER_NOISE_DB = 6.0
LEAST_CONTRAST_DB = 12.0
QUIETEST_DB = -65.0

LEAST_S = 5.0
GOOD_S = 10.0
MOST_S = 30.0
# A recording of a voice is short. The rest of a long file is not read.
MOST_READ_S = 600.0


class SampleError(RuntimeError):
    """The recording cannot be a sample of a voice; the text is shown to the user."""


def find_speech(samples: Samples, rate: int) -> npt.NDArray[np.bool_]:
    """For every sample, whether somebody speaks there. A steady noise is not speech."""
    size = int(FRAME_S * rate)
    count = len(samples) // size
    result = np.zeros(len(samples), np.bool_)
    if count <= LOUD_FRAMES:
        return result
    frames = samples[: count * size].reshape(count, size)
    levels = 10 * np.log10(np.mean(np.square(frames, dtype=np.float64), axis=1) + 1e-12)
    loud = float(np.sort(levels)[-LOUD_FRAMES])
    noise = float(np.percentile(levels, 10))
    if loud < QUIETEST_DB or loud - noise < LEAST_CONTRAST_DB:
        return result
    is_speech = levels > max(loud - SPEECH_RANGE_DB, noise + OVER_NOISE_DB, QUIETEST_DB)
    around = round(AROUND_S / FRAME_S)
    is_speech = np.convolve(is_speech, np.ones(2 * around + 1), "same") > 0.5
    result[: count * size] = np.repeat(is_speech, size)
    return result


def read(path: Path, rate: int) -> Samples:
    """The sound of a file, mono."""
    parts: list[npt.NDArray[np.float32]] = []
    length = 0
    try:
        with av.open(str(path)) as container:
            if not container.streams.audio:
                raise SampleError(f"There is no sound in '{path.name}'.")
            resampler = av.AudioResampler(format="flt", layout="mono", rate=rate)
            for frame in container.decode(container.streams.audio[0]):
                for part in resampler.resample(frame):
                    parts.append(part.to_ndarray().reshape(-1).astype(np.float32))
                    length += len(parts[-1])
                if length >= MOST_READ_S * rate:
                    break
            for part in resampler.resample(None):
                parts.append(part.to_ndarray().reshape(-1).astype(np.float32))
    except FileNotFoundError as error:
        raise SampleError(f"The file '{path.name}' was not found.") from error
    except (OSError, ValueError, av.error.FFmpegError) as error:
        raise SampleError(f"The file '{path.name}' cannot be read: {error}") from error
    return np.concatenate([np.zeros(0, np.float32), *parts])


def read_sample(path: Path, rate: int) -> tuple[Samples, float]:
    """The speech of a recording without the pauses, at most `MOST_S`, and how long all of it is."""
    sound = read(path, rate)
    speech = sound[find_speech(sound, rate)]
    seconds = len(speech) / rate
    if seconds < LEAST_S:
        found = f"{seconds:.0f} s of speech" if seconds >= 0.5 else "no speech"
        raise SampleError(
            f"'{path.name}' has {found} without the pauses. At least {LEAST_S:.0f} s are needed, "
            f"{GOOD_S:.0f}-{MOST_S:.0f} s are best."
        )
    return speech[: int(MOST_S * rate)], seconds
