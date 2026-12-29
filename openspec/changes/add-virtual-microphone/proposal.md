# Add a virtual microphone and a voice graph

## Why

Streamers want the same control over their voice as over their picture: a cleaner voice (noise gate, EQ,
compressor), effects (pitch, robot, reverb), sounds from events and, later, a replaced voice. Zoom and OBS take
sound only from a microphone device, so vtube-studio needs a virtual microphone next to its virtual camera.

Today the microphone is listened to only by `VoiceAnalyzer` for the mouth of the character
(`godot/tracking/microphone.gd`), and the docs promise that the sound is not sent anywhere.

## What changes

- A new port type `audio` in the node graph, with "Microphone", "Voice output", "Mix" and effect nodes.
  The audio part of the graph runs on Godot audio buses, apart from the texture nodes.
- Built-in effect nodes on top of Godot audio effects: noise gate, EQ, filters, compressor, limiter, reverb,
  delay, chorus, distortion, pitch shift. Their parameters can be linked to channels like other nodes.
- A "Virtual microphone" output in vtube-output: Godot sends the processed sound, vtube-output plays it into a
  virtual device. Linux: a PipeWire device created and removed by vtube-studio, no driver. Windows: VB-CABLE,
  installed by the user. macOS: BlackHole, installed by the user.
- An "Audio delay" of the output, so that the voice matches the lips in the delayed video.
- The privacy promise changes: the microphone sound leaves the application only while the virtual microphone
  output is on, and the docs say so.
- Later stages: own DSP effects as a GDExtension, and voice replacement with a neural model in an optional
  `vtube-voice` process.

Related backlog tasks: wsn6z (loudness as the cause of an event), khgm9 (an event or a script plays a sound),
ksrnk (video is recorded without sound), eqpaw (latency is not measured).

## Capabilities

### New capabilities

- `audio-graph`: audio ports, nodes and the audio runner.
- `virtual-microphone`: the output device on each system, the delay, privacy and errors.
- `voice-replacement`: an optional neural voice changer (later stage).

## Impact

- Code: `godot/graph/node_registry.gd`, `godot/editor/node_view.gd`, `godot/tracking/microphone.gd`,
  a new `godot/audio/` folder, `godot/bridge/protocol.gd`, `vtube-protocol`, `vtube-output` (`sinks.py`,
  `output.py`, `recording.py`), a new optional `vtube-voice` package.
- Dependencies: `sounddevice` (PortAudio, MIT) in vtube-output. VB-CABLE and BlackHole are installed by the user
  and are not shipped.
- Docs: `docs/installation.md`, `docs/avatars.md` (privacy text), `docs/settings.md`, a new `docs/voice.md`.
- Systems: Linux first (PipeWire), then Windows and macOS. Each stage is checked on the systems it covers.
- Latency and FPS: the video path does not change. The voice gets about 30–60 ms from Godot buses, the socket and
  PortAudio, plus the FFT window of pitch shift and 100–300 ms for neural replacement. Stage 0 measures it.
