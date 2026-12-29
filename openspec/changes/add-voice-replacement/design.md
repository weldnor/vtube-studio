# Design: voice replacement

## Context

- `AudioGraphRunner` runs the sound nodes on the buses of Godot. A bus effect cannot wait for another process, so the
  node splits the graph: capture before it, playback after it.
- The virtual microphone has an "Audio delay" that follows the measured latencies of the picture and the sound.
- The single-file build has Python 3.12 and numpy inside, but no pip.

## Goals / Non-goals

Goals: another voice in a call, on the computer of the user, without looking for models or converting them.

Non-goals: training models, RVC voices, a cloud service, an input of the node for a sample from "Sound file" (the
choice of a file in the node gives the same).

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
| Download | 66 MB | 56 MB as int8, 17 MB more and a 387 MB speaker encoder for own voices |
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

### 3. Voices

Each model has its own numbers for a voice. The ready voices ship with the numbers for both and a short preview; their
recordings come from open speech corpora with attribution. For a voice of the user a copy of the recording is kept in
the data folder, not in the project, so that its numbers can be made for the other model later. The docs and the dialog say that the voice of another person needs their consent.

Rejected: a catalog that users fill (the consent of the owners cannot be checked).

### 4. ONNX Runtime

The same runtime runs both models. On Windows it is `onnxruntime-directml`, 25 MB, which has the processor inside too.
On Linux and macOS the usual package (28 and 23 MB) runs MeanVC2 on the processor. OpenVoice V2 there needs CUDA (251 MB
and the CUDA libraries) or CoreML; both have to be measured before they are offered.

Rejected: PyTorch (4.2 GB, and five times slower than DirectML on the networks of RVC).

### 5. The delay

When the voice is later than the picture, the "Audio delay" is 0 and the node suggests the difference as "Video delay"
of the virtual camera, with a button. "Video delay" is 0 by default and only the user changes it.

Rejected: delaying the picture without asking (the user sees themselves late in the call).

## Risks / Trade-offs

- Words get less clear: with OpenVoice V2 14% of Russian words are heard wrong against 6% in the originals, with MeanVC2
  30%. Mitigation: a note on the node and "Try it" before a call.
- No GPU: a step of OpenVoice V2 needs 460-520 ms on an i5-11600 for 163 ms of sound. Mitigation: MeanVC2.
- Two models are twice the work to test and to keep. Mitigation: one interface and the same tests for both.
- The speaker encoder is CC BY-SA 3.0. Mitigation: it is downloaded from its page and not shipped, with attribution.
- OpenVoice V2 takes the GPU from the renderer. Mitigation: 18 ms of every 81 ms here; measure the FPS with the final node.
- OpenVoice V2 needs a profile of the voice of the user too. The measurements took it from the whole phrase; the node
  has to learn it from the first seconds, and this is not measured yet.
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

## Open questions

None.
