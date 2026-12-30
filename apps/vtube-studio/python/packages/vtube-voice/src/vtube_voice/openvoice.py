"""OpenVoice V2, the tone color converter: any language, on a GPU.

The model converts whole recordings. Here it gets a window that slides over the sound: the past, a few new
frames and some of the future, and only the new ones are used.

OpenVoice V2 is MIT licensed, https://github.com/myshell-ai/OpenVoice.
"""

from __future__ import annotations

import time
from pathlib import Path
from typing import Any

import numpy as np

from .model import NoGpuError, Numbers
from .resample import Samples
from .speech import find_speech

RATE = 22_050
HOP = 256
FFT = 1024
BINS = FFT // 2 + 1
CHANNELS = 192  # of the noise
EDGE = (FFT - HOP) // 2  # a frame begins this much before its own samples
WINDOW = (0.5 - 0.5 * np.cos(2 * np.pi * np.arange(FFT) / FFT)).astype(np.float32)

# Frames of 11.6 ms. Measured, see design.md of the change add-voice-replacement.
PAST = 96
NEW = 7
FUTURE = 16
FADE = 2  # between two windows
ALL = PAST + NEW + FUTURE

# Seconds of the speech of the user. After the first number the voice is heard, after the others it gets
# more exact.
LEARN_S = (2.0, 5.0, 10.0)
LOOK_EVERY_S = 0.25
MEMORY_S = 30.0


def spectrogram(samples: Samples) -> Samples:
    """Frames x bins, the frames begin every `HOP` samples."""
    count = 1 + (len(samples) - FFT) // HOP
    frames = np.lib.stride_tricks.sliding_window_view(samples, FFT)[: count * HOP : HOP]
    spectrum = np.fft.rfft(frames * WINDOW, axis=1)
    result: Samples = np.sqrt(np.square(np.abs(spectrum)) + 1e-6).astype(np.float32)
    return result


class OpenVoice:
    rate = RATE
    step_s = NEW * HOP / RATE

    def __init__(self, ort: Any, folder: Path) -> None:
        options = ort.SessionOptions()
        options.log_severity_level = 3
        options.enable_mem_pattern = False  # DirectML needs it
        try:
            if "DmlExecutionProvider" not in ort.get_available_providers():
                raise NoGpuError("ONNX Runtime has no DirectML here")
            self._converter = ort.InferenceSession(
                str(folder / "converter.onnx"),
                options,
                providers=["DmlExecutionProvider", "CPUExecutionProvider"],
            )
        except NoGpuError:
            raise
        except Exception as error:  # ONNX Runtime has its own classes for each code
            raise NoGpuError(str(error)) from error
        # Without a GPU the session quietly goes to the processor, which is far too slow.
        if self._converter.get_providers()[0] != "DmlExecutionProvider":
            raise NoGpuError("DirectML found no GPU")
        self._encoder = ort.InferenceSession(
            str(folder / "ref_encoder.onnx"), options, providers=["CPUExecutionProvider"]
        )

    def describe(self, speech: Samples) -> Numbers:
        frames = spectrogram(np.pad(speech, EDGE, mode="reflect"))
        voice: Numbers = self._encoder.run(None, {"spec": frames[None]})[0][..., None]
        return voice

    def time_step(self) -> float:
        voice = np.zeros((1, 256, 1), np.float32)
        frames = np.full((ALL, BINS), 1e-3, np.float32)
        started = time.perf_counter()
        self.run(frames, voice, voice)
        return time.perf_counter() - started

    def open(self) -> OpenVoiceConversion:
        return OpenVoiceConversion(self)

    def run(self, frames: Samples, user: Numbers, voice: Numbers) -> Samples:
        """`ALL` frames to samples. Without noise: it makes the words less clear."""
        feed = {
            "spec": frames.T[None],
            "noise": np.zeros((1, CHANNELS, ALL), np.float32),
            "src_se": user,
            "tgt_se": voice,
        }
        result: Samples = self._converter.run(None, feed)[0][0, 0]
        return result


class OpenVoiceConversion:
    def __init__(self, model: OpenVoice) -> None:
        self._model = model
        self.strength = 1.0
        self._voice: Numbers | None = None
        self._user: Numbers | None = None
        self._learnt = 0  # how many of LEARN_S are done
        self._memory: Samples = np.zeros(0, np.float32)  # what the user said while it learns
        self._unseen = 0  # samples in the memory that nobody has looked at
        self.restart()

    def restart(self) -> None:
        self._samples: Samples = np.zeros(EDGE, np.float32)
        self._frames: Samples = np.full((PAST, BINS), 1e-3, np.float32)
        self._tail: Samples | None = None

    def set_voice(self, voice: Numbers) -> None:
        self._voice = voice

    @property
    def is_learning(self) -> bool:
        return self._user is None

    def learn(self, samples: Samples) -> None:
        speech = samples[find_speech(samples, RATE)]
        if len(speech) >= FFT:
            self._user = self._model.describe(speech)
            self._learnt = len(LEARN_S)

    def convert(self, samples: Samples) -> Samples:
        if self._learnt < len(LEARN_S):
            self._listen(samples)
        self._samples = np.concatenate((self._samples, samples))
        if len(self._samples) >= FFT:
            frames = spectrogram(self._samples)
            self._samples = self._samples[len(frames) * HOP :]
            self._frames = np.concatenate((self._frames, frames))
        parts = [np.zeros(0, np.float32)]
        while len(self._frames) >= ALL:
            parts.append(self._step(self._frames[:ALL]))
            self._frames = self._frames[NEW:]
        return np.concatenate(parts)

    def _step(self, frames: Samples) -> Samples:
        if self._user is None or self._voice is None:
            return np.zeros(NEW * HOP, np.float32)
        # Far from the voice of the user the model may lose the words.
        voice = self._user + (self._voice - self._user) * np.float32(self.strength)
        result = self._model.run(frames, self._user, voice)
        result = result[PAST * HOP : (PAST + NEW + FADE) * HOP].copy()
        up = np.linspace(0, 1, FADE * HOP, dtype=np.float32)
        result[: FADE * HOP] *= up
        if self._tail is not None:
            result[: FADE * HOP] += self._tail * (1 - up)
        self._tail = result[NEW * HOP :].copy()
        return result[: NEW * HOP]

    def _listen(self, samples: Samples) -> None:
        self._memory = np.concatenate((self._memory, samples))[-int(MEMORY_S * RATE) :]
        self._unseen += len(samples)
        if self._unseen < LOOK_EVERY_S * RATE:
            return
        self._unseen = 0
        speech = self._memory[find_speech(self._memory, RATE)]
        if len(speech) >= LEARN_S[self._learnt] * RATE:
            self._user = self._model.describe(speech)
            while self._learnt < len(LEARN_S) and len(speech) >= LEARN_S[self._learnt] * RATE:
                self._learnt += 1
            if self._learnt == len(LEARN_S):
                self._memory = np.zeros(0, np.float32)
