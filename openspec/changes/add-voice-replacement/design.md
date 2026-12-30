# Design: voice replacement

## Context

- `AudioGraphRunner` runs the sound nodes on the buses of Godot. A bus effect cannot wait for another process, so the
  node splits the graph: capture before it, playback after it.
- The virtual microphone has an "Audio delay" that follows the measured latencies of the picture and the sound.
- The single-file build has Python 3.12 and numpy inside, but no pip.

## Goals / Non-goals

Goals: another voice in a call, on the computer of the user, without looking for models or converting them.

Non-goals: training models, RVC voices, a cloud service, ready voices, effects between "Sound file" and "sample".

## Decisions

### 1. A separate process, its code in the application

`vtube-voice` is a Python package with a socket on `127.0.0.1`, started on demand like `vtube-hotkeys`. Its code is
small and ships with the application. The runtime and the model are downloaded on first use into the data folder of
the application: a wheel of ONNX Runtime from PyPI is unpacked and added to `sys.path`, which works without pip.

Rejected: running the model inside Godot (no GPU runtime for it there); a cloud service (sends the voice away); a
published package (releases and versions to keep in step, for a few kilobytes of code).

### 2. Two models behind one interface

| | OpenVoice V2 | MeanVC2 |
|---|---|---|
| For | computers with a GPU, any language | computers without one, English and Chinese |
| Runs on | DirectML | processor, 2 threads |
| Download | 66 MB | 460 MB: 56 MB as int8, 17 MB to read a sample and a 387 MB speaker encoder |
| License | MIT | Apache-2.0, the speaker encoder CC BY-SA 3.0 |
| Sound | 22 kHz | 16 kHz |

`vtube-voice` has one interface for both: set a voice, give samples, take samples. Everything else (the socket, the
downloads, the node, the delay) does not know which model works.

OpenVoice V2 is not made for streaming, so it converts a sliding window: 96 frames of the past, 7 new ones and 16 of the
future, 11.6 ms each, with a cross-fade of 2 frames and no sampling noise. MeanVC2 is made for streaming and takes
160 ms at a time.

"Automatic" times a few steps of OpenVoice V2 after the download and takes MeanVC2 when they are too slow or there is no
GPU. It decides once and keeps the result for this computer; it never changes the model during a call, as that is
heard.

Rejected: only OpenVoice V2 (nothing for computers without a GPU); only MeanVC2 (a third of Russian words is heard
wrong); choosing by the language of the user (the application does not know it); RVC (every voice must be trained, and
voices come as `.pth` files that hold pickled code).

### 3. The voice is a sample from "Sound file"

"Voice changer" has two sound inputs: "audio" is the voice to change, "sample" is the voice to change it to. A dropped
MP3 already makes a "Sound file" node, and "Sound recording" → "Use as a Sound file" makes one from the microphone. The
file is read as a whole, so "Play", "Loop" and "Volume" of the node do not matter for the sample.

The type of both inputs stays `audio`. A port is a stream unless it is marked as a constant:

- the output of "Sound file" is marked: its sound is known as a whole;
- the input "sample" is marked: it takes only a constant.

A constant goes where a stream is expected, so "Sound file" works with effects as before. A stream does not go into
"sample", and the editor says why. `camera_only` of "Person mask" is a limit of the same kind. The output of an effect is
a stream, also after a file. A link into a constant input is drawn dashed: nothing flows through it.

"sample" is optional for the graph, so that a missing link is not an error of the project: the voice passes through
unchanged and the node says what to link.

The length counts only speech, without the pauses. Less than 5 seconds is refused, less than 10 works with a note that
a longer recording is closer to the voice, and only the first 30 seconds are used. 10-30 seconds is what the docs
advise. Others do about the same: the code of OpenVoice refuses 5 seconds of speech and less, GPT-SoVITS takes 3-10
seconds, XTTS uses 10 by default and F5-TTS cuts at 12. MeanVC2 names no length; the numbers of task 2.9 are below.

Each model has its own numbers for a voice. They are made once for a file and a model, and kept in the data folder by
the checksum of the file. The recording is a file of the project like a picture, so the export takes it along. The
export says so, and the docs and the node say that the voice of another person needs their consent.

Rejected: a "Voice" node with a port type of its own (one more node and type for what a file already is); a choice of a
file in the voice changer (not seen in the graph, and a second way to add a sound); ready voices (recordings, licenses
and previews to keep, for voices that others have too); a catalog that users fill (the consent of the owners cannot be
checked).

### 4. ONNX Runtime

The same runtime runs both models. On Windows it is `onnxruntime-directml`, 25 MB, which has the processor inside too.
On Linux the usual package (17 MB) runs MeanVC2 on the processor. OpenVoice V2 there needs CUDA (251 MB and the CUDA
libraries), which is not measured in the node, so it is not offered. Nothing is measured on macOS, neither MeanVC2 on the
processor nor OpenVoice V2 with CoreML: the node says that it is not available on this system yet.

Rejected: PyTorch (4.2 GB, and five times slower than DirectML on the networks of RVC).

### 5. The delay

When the voice is later than the picture, the "Audio delay" is 0 and the node suggests the difference as "Video delay"
of the virtual camera, with a button. "Video delay" is 0 by default and only the user changes it.

Rejected: delaying the picture without asking (the user sees themselves late in the call).

### 6. Pauses and loudness

OpenVoice V2 turns noise in a pause into a comb of harmonics of its frame rate, 86 Hz, about 5 dB quieter than the noise. It also
converts very quiet and very loud speech differently from speech at -20 dB. So `vtube-voice` brings the voice to one loudness before
the model and silences the pauses after it. The pauses are found in the sound that comes in, which is ahead of the converted one, so the
gate opens before a word and adds no latency. Until a voice was heard, the gate is open.

Measured with OpenVoice V2 and 4 s of noise from -90 to -40 dB after speech: the pause was -87 to -45 dB before and is digital
silence now. In 20 s of speech with noise at -65 and -50 dB, at three volumes, none of the 747 frames of speech was cut.
MeanVC2 goes through the same code, but was not measured with it.

Rejected: a "Noise gate" node after the voice changer (it follows the microphone, so it would cut the ends of words).

### 7. Strength

OpenVoice V2 describes a voice with 256 numbers, so the target may lie between the voice of the user and the sample. One
recording of a user, 4 s of a quiet male voice from a distance converted to a female one, was lost completely at full strength
and mostly heard right at 50-70%:

| Strength | Whisper large-v3-turbo hears | Like the sample |
|---|---|---|
| 100% | nothing of the phrase | 0.69 |
| 70% | the count and a part of the question | 0.64 |
| 50% | nearly all | 0.45 |

Clean synthetic speech was heard right at 100% with the same sample, also with the noise of the same room. Neither a longer window
nor the whole phrase at once helped. The default stays 100%. MeanVC2 does not know the voice of the user, so it has no strength.

## Risks / Trade-offs

- Words get less clear: with OpenVoice V2 14% of Russian words are heard wrong against 6% in the originals, with MeanVC2
  30%. Mitigation: a note on the node and "Try it" before a call.
- No GPU: a step of OpenVoice V2 needs 460-520 ms on an i5-11600 for 163 ms of sound. Mitigation: MeanVC2.
- Two models are twice the work to test and to keep. Mitigation: one interface and the same tests for both.
- The speaker encoder is CC BY-SA 3.0. Mitigation: it is downloaded from its page and not shipped, with attribution. Every
  user of MeanVC2 needs it.
- Without ready voices the node does nothing until the user has a recording. Mitigation: the node says what to link, and
  the docs show how to record a sample.
- MeanVC2 needs 460 MB, most of it for the speaker encoder. Mitigation: the size is shown before the download.
- A project that is sent to others carries the recording of a voice. Mitigation: the export says so.
- OpenVoice V2 takes the GPU from the renderer. Mitigation: 18 ms of every 81 ms here; measure the FPS with the final node.
- OpenVoice V2 needs a profile of the voice of the user too. While it learns, the output is silent, so that the real
  voice is not heard in a call by accident. Two seconds of speech are enough, see "Measured in section 2".
- The ONNX files are made by a third party. Mitigation: a pinned revision and checksums.

## Measured in task 1.1

Windows 11, RTX 5060 Ti, i5-11600. Eight Russian phrases of FLEURS (four men, four women) and two English ones, each
converted to a male and a female voice. Whisper large-v3-turbo counts wrong words (WER) and letters (CER); the likeness
is the cosine of WavLM speaker embeddings. Nobody has judged by ear how natural the voices are.

| Variant | Russian WER / CER | English WER / CER | Like the target (Russian) | Step |
|---|---|---|---|---|
| originals | 6% / 1.3% | 7% / 3.7% | - | - |
| MeanVC2 fp32, CPU | 33% / 13.6% | 9% / 2.5% | 0.89 | 20 ms per 160 ms |
| MeanVC2 int8, CPU | 30% / 13.5% | 9% / 2.7% | 0.89 | 15 ms per 160 ms |
| OpenVoice, whole phrase | 18% / 4.3% | 18% / 8.7% | 0.85 | - |
| OpenVoice, 14 frames, 8 ahead, noise, CUDA | 18% / 6.7% | 31% / 16.6% | 0.83 | 25 ms per 163 ms |
| the same, 16 ahead, no noise, CUDA | 13% / 3.7% | 14% / 4.5% | 0.83 | 37 ms per 163 ms |
| **7 frames, 16 ahead, no noise, DirectML** | 14% / 4.1% | 14% / 6.1% | 0.83 | 18 ms per 81 ms |

- The chosen variant of OpenVoice V2 is late by 81 + 186 + 18 = 285 ms, without the buses and the socket. That of MeanVC2
  (int8) is not measured here; the author of its ONNX files gives 330-400 ms.
- English has only four conversions, so its numbers are rough.
- An earlier comparison on the networks of RVC v2 (1.28 s of context): DirectML fp16 17 ms, CUDA fp16 49 ms, PyTorch fp16
  80 ms. The application kept 30 FPS at 1280x720 with each of them.

## Measured in section 2

The same computer and phrases, through the code of `vtube-voice` as a stream of 48 kHz.

| Variant | Russian WER / CER | English WER / CER | Like the target (Russian) |
|---|---|---|---|
| OpenVoice V2, the voice learnt from the whole phrase | 15% / 3.4% | 18% / 6.7% | 0.84 |
| **OpenVoice V2, learnt after 2 s of speech** | 15% / 4.4% | 23% / 9.5% | 0.85 |
| OpenVoice V2, learnt after 3 s of speech | 19% / 5.7% | 28% / 11.2% | 0.84 |
| **MeanVC2 int8** | 32% / 11.1% | 10% / 4.9% | 0.89 |

- Russian is as clear as in task 1.1 with both models. English with OpenVoice V2 is worse than there (23% against 14%), but
  these are four conversions. Waiting for 3 s of speech does not help, so the voice is heard after 2 s, and it is learnt
  again after 5 and 10 s. In real speech 2 s came 2.3-3.4 s after the first word.
- Latency of the conversion alone, at most: OpenVoice V2 296 ms, MeanVC2 371 ms. In Godot, with the socket and the stock of
  the player: about 380 ms and 430-470 ms. The node shows this number.
- FPS of the virtual camera at 1280x720 with the New Year template: 29.9 without the node, 29.8 with OpenVoice V2 and 29.8
  with MeanVC2. The picture takes 38, 40 and 39 ms.
- "Automatic" takes OpenVoice V2 here: 22-27% of the real time.

Likeness by the length of the sample: 10 English speakers of LibriSpeech, two Russian phrases to each. The cosine is with
speech of the speaker that is not in the sample; two different speakers have 0.65.

| Speech in the sample | OpenVoice V2 | MeanVC2 |
|---|---|---|
| 5 s | 0.73 | 0.79 |
| 10 s | 0.74 | 0.79 |
| 30 s | 0.75 | 0.79 |

So 5 seconds are enough as the lower limit. A longer clean recording gives very little with OpenVoice V2 and nothing with
MeanVC2.

MeanVC2 on Linux x86_64 (a container on the same computer): a step takes 14 ms, p95 26 ms, 11% of the real time, the same
as on Windows, and the words are as clear. It is offered there.

The single-file build: `vtube-voice`, frozen alone with PyInstaller, loads the downloaded runtime and converts with both
models.

## Open questions

None.
