# Add voice replacement with a neural model

## Why

Effects change the pitch and the timbre of a voice, but they do not make another voice. Characters of streamers often
need one. This was the last stage of `add-virtual-microphone`; it is a change of its own, because nothing else depends
on it and it needs its own decisions about the runtime and the downloads.

## What changes

- A "Voice changer" node that sends the dry voice to a local process and returns it in another voice.
- The voice is taken from a short recording: a "Sound file" node linked to the "sample" input of the voice changer.
  Nothing is trained, and there are no ready voices.
- Ports know whether their sound is a constant or a stream: a file is known as a whole, a microphone is not. "sample"
  takes only a constant.
- The export of a project says that a recording of a voice goes with it.
- Two models: OpenVoice V2 on a GPU and MeanVC2 on a processor. The application suggests one for the computer, the user
  may take the other.
- The application downloads the model and the runtime itself, after the user agrees and sees the size.
- "Try it": the user says a phrase and hears it in the new voice before a call.
- The latency of the conversion on the node, and a button that sets the delay of the virtual camera when the voice is
  later than the picture.
- A "Video delay" of the virtual camera, 0 by default.

Depends on `add-virtual-microphone`: the audio graph, the virtual microphone and its "Audio delay".

## Capabilities

### New capabilities

- `voice-replacement`: an optional neural voice changer.

## Impact

- Code: a new package `vtube-voice`, a node and the constant ports in `godot/graph/node_registry.gd`, the links in
  `godot/editor/graph_view.gd`, `godot/editor/export_dialog.gd`, `godot/audio/`, `vtube-launcher` (starts
  the process), `docs/voice.md`.
- Dependencies: ONNX Runtime and the chosen model (OpenVoice V2 or MeanVC2), downloaded only when the node is used.
- Systems: Windows is measured, with a GPU and with a processor only. Linux and macOS are not; MeanVC2 needs no GPU
  there.
- Latency and FPS: the voice gets about 300-400 ms later. OpenVoice V2 shares the GPU with the renderer, MeanVC2 does
  not use it. Without the node nothing
  changes.
