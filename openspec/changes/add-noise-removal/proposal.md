# Add noise removal with a neural model

## Why

"Noise gate" knows only how loud a sound is. Keys, a mouse, knocks and dishes are as loud as a voice, so they open it, and
they stay under the words anyway. The others hear them, and "Voice changer" makes it worse: it turns a knock in a pause into
a sound of a voice, and loses words when something knocks during speech (backlog task `tbmas`).

## What Changes

- A "Noise removal" node that takes sounds other than speech out of the sound, in the pauses and under the words. It works with
  and without "Voice changer".
- One parameter, "Amount": from nothing to everything that the model finds, everything by default.
- The model works on the processor of this computer. The application downloads it after the user agrees and sees the size.
- When the node cannot work, the sound goes through unchanged and the node says why.
- The node shows how much later it makes the sound. The delay of the voice counts it together with the one of "Voice changer".
- "Noise gate" stays: it needs no download and adds no delay.

Depends on `add-voice-replacement`: the local process, the downloads after consent and the way of a sound out of the graph and back.

## Capabilities

### New Capabilities

- `noise-removal`: an optional node that removes sounds other than speech with a local model.

### Modified Capabilities

None. `voice-replacement` and `audio-graph` are not archived yet, and what they require does not change.

## Impact

- Code: the package `vtube-voice` (the model, a second role of the process), `vtube-launcher` (starts it),
  `godot/bridge/voice_link.gd`, `godot/audio/audio_graph_runner.gd`, `godot/graph/node_registry.gd`, `godot/graph/project.gd`,
  `godot/control/live_show.gd`, the panel of the node in `godot/editor/`, `docs/voice.md`.
- Dependencies: DPDFNet 48 kHz, an ONNX file of 10.5 MB under Apache-2.0, and the ONNX Runtime of `add-voice-replacement` (25 MB), which
  is downloaded only once for both nodes.
- Systems: checked on Windows; on Linux the model was measured, and the node is offered there. macOS has no runtime yet, so the
  node says that it is not available.
- Latency: the model itself makes the sound 50 ms later. With the way to the process and back it is 104-115 ms, see design.md. Together with OpenVoice V2 that is about half a second.
- FPS: the GPU is not used, about a third of one processor core is. The FPS does not change.
- Without the node nothing changes: no process, no download, no delay.
