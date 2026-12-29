# Add voice replacement with a neural model

## Why

Effects change the pitch and the timbre of a voice, but they do not make another voice. Characters of streamers often
need one. This was the last stage of `add-virtual-microphone`; it is a change of its own, because nothing else depends
on it and it needs its own decisions about the runtime and the downloads.

## What changes

- A "Voice changer" node that sends the dry voice to a local process and returns the converted voice.
- An optional package `vtube-voice` that runs a voice conversion model (RVC-like) on the GPU. It is downloaded only
  when the node is used for the first time, after the user agrees.
- The latency of the conversion on the node, and advice about the delay of the virtual camera when the voice is later
  than the picture.

Depends on `add-virtual-microphone`: the audio graph, the virtual microphone and its "Audio delay".

## Capabilities

### New capabilities

- `voice-replacement`: an optional neural voice changer.

## Impact

- Code: a new optional package `vtube-voice`, a node in `godot/graph/node_registry.gd`, `godot/audio/`,
  `vtube-launcher` (starts the process), `docs/voice.md`.
- Dependencies: a neural runtime, only inside the optional package.
- Systems: Windows, Linux and macOS. Which of them get a GPU runtime is an open question of design.md.
- Latency and FPS: the voice gets 100–300 ms later. The model and the renderer share the GPU, so the FPS with the
  model running must be measured. Without the node nothing changes.
