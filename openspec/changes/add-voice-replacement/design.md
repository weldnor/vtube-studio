# Design: voice replacement

## Context

- `AudioGraphRunner` runs the sound nodes on the buses of Godot. A bus effect cannot wait for another process, so the
  node splits the graph: capture before it, playback after it.
- The virtual microphone has an "Audio delay" that follows the measured latencies of the picture and the sound.

## Goals / Non-goals

Goals: another voice in a call with a model file of the user, on their own computer.

Non-goals: training models, shipping or downloading voices, a cloud service.

## Decisions

### 1. A separate optional process

`vtube-voice` is a Python package with a socket on `127.0.0.1`. It is installed only when the node is used.

Rejected: running the model inside Godot (no GPU runtime for it there); a cloud service (sends the voice away); a
dependency of the main package (gigabytes for everybody).

### 2. Models are files of the user

The application ships and downloads no voices, and the docs say that imitating a real person needs their consent.

Rejected: a catalog of voices (their terms and the consent of their owners cannot be checked).

### 3. The delay

When the voice is later than the picture, the "Audio delay" is 0 and the node suggests the difference as a delay of the
virtual camera.

Rejected: delaying the picture without asking (the user sees themselves late in the preview and in the call).

## Risks / Trade-offs

- The model takes the GPU from the renderer. Mitigation: measure the FPS first, see task 1.1.
- Large downloads. Mitigation: the size is shown before, and the voice passes through until they are ready.
- Model files in the pickle format can run code when they are opened. Mitigation: load only weights, or a safe format.

## Open questions

- Which runtime: ONNX Runtime (smaller; DirectML, CUDA, CoreML) or PyTorch (runs RVC models as they are, several GB)?
- RVC needs helper models for features of speech and for pitch. They are not voices. May the application download them,
  or does the user choose these files too?
- The virtual camera has no "Video delay" today. Is it a part of this change?
