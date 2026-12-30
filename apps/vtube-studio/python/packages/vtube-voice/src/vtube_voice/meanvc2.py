"""MeanVC2: made for streams, runs on the processor. English and Chinese are clear, others less.

The way of the sound through the networks follows `runtime/run_rt.py` of MeanVC2 and its port to ONNX,
both Apache-2.0: https://github.com/ASLP-lab/MeanVC2, https://huggingface.co/kiarina/MeanVC2-ONNX.
The speaker encoder, WavLM-Large with ECAPA-TDNN of Microsoft UniSpeech, is CC BY-SA 3.0:
https://github.com/microsoft/UniSpeech/tree/main/downstreams/speaker_verification.
"""

from __future__ import annotations

import time
from pathlib import Path
from typing import Any

import numpy as np

from .model import Numbers
from .resample import Samples

RATE = 16_000
PART = 320  # 20 ms; the networks run as soon as they have enough
THREADS = 2
STEPS = 3  # of the decoder
HOP = 160
FBANK = 400  # samples of one frame of the features

ASR_WINDOW = 19  # frames
ASR_STRIDE = 16
ASR_CACHE = 8
ASR_FRAMES = 4  # that come out of one window
NEW = 12  # frames of the decoder
AHEAD = 4
MELS = 80
FORGET_AFTER = 4000  # frames; the positions of the networks end somewhere
OVERLAP = 2  # frames of the vocoder
FADE = 160  # samples


class MeanVC2:
    rate = RATE
    step_s = ASR_STRIDE * HOP / RATE

    def __init__(self, ort: Any, folder: Path) -> None:
        self._ort = ort
        self._folder = folder
        self._timed: MeanVC2Conversion | None = None
        self.fbank, self.asr, self.gtm, self.dit, self.vocos = (
            self._session(name, THREADS)
            for name in ("fbank", "asr.int8", "gtm", "dit.int8", "vocos.int8")
        )

    def _session(self, name: str, threads: int) -> Any:
        options = self._ort.SessionOptions()
        options.log_severity_level = 3
        options.intra_op_num_threads = threads
        options.inter_op_num_threads = 1
        return self._ort.InferenceSession(
            str(self._folder / f"{name}.onnx"), options, providers=["CPUExecutionProvider"]
        )

    def describe(self, speech: Samples) -> Numbers:
        # 387 MB that are needed only here.
        encoder = self._session("speaker.int8", 0)
        voice: Numbers = encoder.run(None, {encoder.get_inputs()[0].name: speech[None]})[0]
        return voice.reshape(1, 256).astype(np.float32)

    def time_step(self) -> float:
        if self._timed is None:
            self._timed = self.open()
            self._timed.set_voice(np.zeros((1, 256), np.float32))
        started = time.perf_counter()
        self._timed.convert(np.zeros(ASR_STRIDE * HOP, np.float32))
        return time.perf_counter() - started

    def open(self) -> MeanVC2Conversion:
        return MeanVC2Conversion(self)


class MeanVC2Conversion:
    is_learning = False  # it does not need to know the voice of the user
    strength = 1.0  # and so there is nothing between the two voices

    def __init__(self, model: MeanVC2) -> None:
        self._model = model
        self._voice: Numbers = np.zeros((1, 256), np.float32)
        self._voice_memory: list[Any] = []
        self._random = np.random.default_rng(0)
        self.restart()

    def restart(self) -> None:
        self._input: Samples = np.zeros(0, np.float32)
        # Of the features and the speech recognizer.
        self._rest: Samples = np.zeros(0, np.float32)
        self._frames: Samples = np.zeros((0, MELS), np.float32)
        self._asr_offset = ASR_CACHE
        self._asr_caches = [
            np.zeros((6, 4, ASR_CACHE, 128), np.float32),
            np.zeros((6, 1, 256, 8), np.float32),
        ]
        self._last_content: Samples | None = None
        self._content: Samples = np.zeros((0, 256), np.float32)
        # Of the decoder and the vocoder.
        self._noise: Samples | None = None
        self._offset = 0
        self._caches = self._empty_caches()
        self._mel: Samples | None = None
        self._tail: Samples | None = None

    def set_voice(self, voice: Numbers) -> None:
        self._voice = voice
        self._voice_memory = self._model.gtm.run(None, {"spks": voice})
        self._caches = self._empty_caches()  # they remember the voice before
        self._offset = 0

    def learn(self, samples: Samples) -> None:
        pass

    def convert(self, samples: Samples) -> Samples:
        self._input = np.concatenate((self._input, samples))
        parts = [np.zeros(0, np.float32)]
        while len(self._input) >= PART:
            parts.append(self._step(self._input[:PART]))
            self._input = self._input[PART:]
        return np.concatenate(parts)

    @staticmethod
    def _empty_caches() -> list[Samples]:
        return [np.zeros((1, 2, 0, 64), np.float32) for _ in range(8)]

    def _step(self, samples: Samples) -> Samples:
        self._content = np.concatenate((self._content, self._recognize(samples)))
        parts = [np.zeros(0, np.float32)]
        while len(self._content) >= NEW + AHEAD:
            parts.append(self._speak(self._decode(self._content[: NEW + AHEAD])))
            self._content = self._content[NEW:]
        return np.concatenate(parts)

    def _recognize(self, samples: Samples) -> Samples:
        """What is said, without the voice: a vector for every 10 ms."""
        self._rest = np.concatenate((self._rest, samples))
        count = 1 + (len(self._rest) - FBANK) // HOP
        if count <= 0:
            return np.zeros((0, 256), np.float32)
        windows = np.lib.stride_tricks.sliding_window_view(self._rest, FBANK)[: count * HOP : HOP]
        frames = self._model.fbank.run(None, {"frames": windows * np.float32(1 << 15)})[0]
        self._rest = self._rest[count * HOP :]
        self._frames = np.concatenate((self._frames, frames))
        if self._asr_offset >= FORGET_AFTER:
            self._asr_offset = max(ASR_CACHE, self._asr_offset - FORGET_AFTER)
        found = [] if self._last_content is None else [self._last_content]
        is_new = False
        while len(self._frames) >= ASR_WINDOW:
            content, *self._asr_caches = self._model.asr.run(
                None,
                {
                    "xs": self._frames[None, :ASR_WINDOW],
                    "offset": np.array(self._asr_offset, np.int64),
                    "required_cache_size": np.array(ASR_CACHE, np.int64),
                    "att_cache": self._asr_caches[0],
                    "cnn_cache": self._asr_caches[1],
                },
            )
            found.append(content[0])
            is_new = True
            self._asr_offset += ASR_FRAMES
            self._frames = self._frames[ASR_STRIDE:]
        if not is_new:
            return np.zeros((0, 256), np.float32)
        content = np.concatenate(found)
        self._last_content = content[-1:]
        return self._stretch(content, ASR_STRIDE + 1)[1:]

    @staticmethod
    def _stretch(content: Samples, size: int) -> Samples:
        """Linear, from the first vector to the last one."""
        places = np.arange(size, dtype=np.float32) * np.float32((len(content) - 1) / (size - 1))
        before = np.minimum(np.floor(places).astype(np.int64), len(content) - 2)
        weight = (places - before.astype(np.float32))[:, None]
        result: Samples = content[before] * (1 - weight) + content[before + 1] * weight
        return result.astype(np.float32)

    def _decode(self, content: Samples) -> Samples:
        """The same words in the new voice, as a mel spectrogram."""
        x = self._random.standard_normal((1, len(content), MELS), dtype=np.float32)
        if self._noise is not None:
            x[:, :AHEAD] = self._noise
        self._noise = x[:, -AHEAD:].copy()
        if self._offset >= FORGET_AFTER:
            self._offset = 0
            self._caches = self._empty_caches()
        feed: dict[str, Any] = {
            "cond": content[None],
            "spks": self._voice,
            "k_mem": self._voice_memory[0],
            "v_mem": self._voice_memory[1],
            "offset": np.array(self._offset, np.int64),
        }
        for i in range(4):
            feed[f"k_cache{i}"], feed[f"v_cache{i}"] = self._caches[2 * i : 2 * i + 2]
        caches: list[Samples] = []
        for step in range(STEPS):
            t = 1.0 - step / STEPS
            feed["x"] = x
            feed["t"] = np.array([t], np.float32)
            feed["r"] = np.array([max(0.0, t - 1.0 / STEPS)], np.float32)
            change, *caches = self._model.dit.run(None, feed)
            x = (x - np.float32(1.0 / STEPS) * change).astype(np.float32)
        self._caches = caches
        self._offset += NEW
        mel: Samples = np.ascontiguousarray(x[:, :NEW].transpose(0, 2, 1))
        return mel

    def _speak(self, mel: Samples) -> Samples:
        if self._mel is not None:
            mel = np.concatenate((self._mel, mel), axis=-1)
        self._mel = mel[:, :, -OVERLAP:]
        wave = self._model.vocos.run(None, {"mel": ((mel + 1) / 2).astype(np.float32)})[0]
        wave = wave.reshape(-1)
        if self._tail is not None:
            down = np.linspace(1, 0, FADE, dtype=np.float32)
            wave[:FADE] = self._tail * down + wave[:FADE] * (1 - down)
        self._tail = wave[-FADE:].copy()
        result: Samples = wave[:-FADE]
        return result
