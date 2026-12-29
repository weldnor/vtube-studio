# Design: virtual microphone and voice graph

## Context

- `godot/tracking/microphone.gd` uses the input API of Godot 4.7 (`AudioServer.input_device`,
  `set_input_device_active`, `get_input_frames`) and feeds only `VoiceAnalyzer`. The microphone opens only while
  a project needs the voice.
- The graph has typed ports (`video`, `mask`); every node is an `EffectNode` that produces a texture.
- vtube-output receives frames from Godot over a local socket and sends them to pyvirtualcam, the browser source
  and the MP4 recorder. The recorder has no sound (ksrnk).
- End-to-end latency is not measured yet (eqpaw); `bridge/latency_stats.gd` collects parts of it.

## Goals / Non-goals

Goals: a processed voice in Zoom and OBS on Linux, Windows and macOS; effects built from nodes; lips in sync with
the voice; the same privacy rules as the camera.

Non-goals: own kernel drivers for Windows or a Core Audio plugin for macOS; music production features; shipping
voice models.

## Decisions

### 1. Audio nodes in the same graph, a separate runner

The node editor gets a new port type `audio` with its own color. Audio nodes are plain data in the project like
other nodes, but an `AudioGraphRunner` turns them into Godot audio buses instead of passes of a `SubViewport`.
A chain of effect nodes becomes one bus with its effects in order; "Mix" sends several buses into one.

Rejected: a separate "Voice" tab with its own graph (two editors to keep in step, and events and links already
live in one project); running audio through `EffectNode` (it is built around textures and frames).

### 2. Built-in Godot effects first, own DSP later

Effect nodes wrap `AudioEffectEQ`, `AudioEffectFilter`, `AudioEffectCompressor`, `AudioEffectLimiter`,
`AudioEffectReverb`, `AudioEffectDelay`, `AudioEffectChorus`, `AudioEffectDistortion`, `AudioEffectPitchShift`.
The noise gate is the only own effect at first, built from the floor that `VoiceAnalyzer` already learns.
Formant shift and other own effects come as a GDExtension in Rust or C++ (stage 9).

Rejected: DSP in GDScript per sample (far too slow at 48 kHz); a Python DSP process (one more hop of latency for
effects that Godot already has).

### 3. Microphone through a bus, captured at the end

The "Microphone" node plays `AudioStreamMicrophone` into its bus; the "Voice output" node puts
`AudioEffectCapture` at the end of the final bus, and the bus does not go to the speakers unless "Monitor" is on.
Stage 0 checks whether `get_input_frames` of `VoiceAnalyzer` and `AudioStreamMicrophone` can read the same input at
once. If not, the analyzer reads the dry signal from a capture on the microphone bus.

Rejected: setting `AudioServer.output_device` to the virtual cable (then the user cannot hear the application, and
Linux has no device to point at).

### 4. vtube-output plays the sound into the device

Godot sends blocks of 10 ms (480 frames of 48 kHz stereo float32) over the existing socket as a new packet type
`audio`, with a timestamp. vtube-output keeps a small jitter buffer and plays them with `sounddevice` (PortAudio):

- Linux: vtube-output creates the device through PipeWire (`pw-loopback`, or a null sink and a source with
  `media.class=Audio/Source`) named "vtube-studio microphone", and removes it on exit. Browsers see it as a
  microphone. PulseAudio without PipeWire uses `module-null-sink` and `module-remap-source`.
- Windows: VB-CABLE. vtube-output writes to "CABLE Input"; Zoom picks "CABLE Output".
- macOS: BlackHole 2ch. vtube-output writes to it; Zoom picks it as the microphone.
- No device: the output fails with a message and a link to Installation, the way the virtual camera does.

Rejected: own drivers now (a signed kernel driver on Windows and a notarized Core Audio plugin on macOS cost more
than the rest of the change); writing from Godot directly to the device (no device selection API per bus, and no
place for the jitter buffer).

### 5. Clock drift

The microphone and the virtual device run on different clocks. vtube-output measures the fill of its buffer and
drops or repeats single frames, or resamples by a fraction of a percent, to keep it near its target.

Rejected: ignoring it (the buffer either runs dry or grows without end after some minutes).

### 6. Audio delay for lip sync

The video reaches Zoom later than the sound would. The "Virtual microphone" output has an "Audio delay" in ms;
by default it is the measured video latency minus the audio latency, shown next to it. With neural replacement the
voice can be later than the picture; then the delay is 0 and the docs explain the "Video delay" of the virtual
camera instead.

Rejected: no delay (lips visibly lead the voice at 100 ms and more).

### 7. Privacy

The microphone opens for the voice only while the "Virtual microphone" output is on or "Monitor" is on. The text
in `docs/avatars.md` and the setting changes from "not sent anywhere" to say exactly when the sound leaves the
application. Recording keeps its own switch (ksrnk).

### 8. Voice replacement as a separate optional process

`vtube-voice` is an optional Python package that runs a voice conversion model (RVC-like) on the GPU. The
"Voice changer" node sends it the dry voice and gets the new one back over a local socket. It is installed and
downloaded only when the node is used. Models are files the user chooses; the application ships none.

Rejected: running the model inside Godot (no GPU runtime for it there); a cloud service (sends the voice away).

## Risks / Trade-offs

- Latency of the voice: buses, capture, socket and PortAudio together. Mitigation: stage 0 measures it before the
  rest is built; the target is under 60 ms without pitch shift.
- Lips and voice out of sync: wrong default delay, or Zoom buffering. Mitigation: measured default and a manual
  setting with a test tone.
- Feedback: monitoring through speakers. Mitigation: "Monitor" is off by default and warns about speakers.
- Zoom's own processing (noise suppression, echo cancellation) can damage effects. Mitigation: docs point to
  "Original sound for musicians".
- External drivers: VB-CABLE or BlackHole missing or renamed. Mitigation: device search by several names and a
  clear message.
- Neural replacement: needs a GPU, large downloads and 100–300 ms. Mitigation: a separate stage and process.

## Licenses

- BlackHole: GPL-3.0. Not shipped or linked; the user installs it. Shipping it in the single-file build would bring
  GPL terms for that part.
- VB-CABLE: donationware. VB-Audio allows shipping the package as is if the user can see that it is a VB-Audio
  donationware application; professional deployments must buy licenses; A+B and C+D cannot be bundled. Plan: the
  user installs it, the docs link to VB-Audio.
- sounddevice and PortAudio: MIT.
- RVC: the code is MIT, but voice models have their own terms, and imitating a real person's voice needs their
  consent. The application loads only models the user chooses.

## Stages

| # | Stage | Depends on | Backlog |
|---|---|---|---|
| 0 | Spike: microphone through a bus and `AudioEffectCapture`, latency, sharing the input with `VoiceAnalyzer` | — | — |
| 1 | `audio` port type, "Microphone", "Voice output", "Mix", audio runner, monitor | 0 | — |
| 2 | Virtual microphone on Linux through PipeWire | 1 | — |
| 3 | Virtual microphone on Windows (VB-CABLE) and macOS (BlackHole) | 2 | — |
| 4 | Effect nodes on built-in effects, linkable parameters | 1 | — |
| 5 | Audio delay for lip sync, default from measured latency | 2 | eqpaw |
| 6 | Voice loudness as the cause of an event | 1, or earlier on the analyzer | wsn6z |
| 7 | Sounds from events and Lua mixed into the voice output | 1, 2 | khgm9 |
| 8 | Recording with sound from the same audio blocks | 2 | ksrnk |
| 9 | Own DSP effects as a GDExtension (formant shift, robot) | 4 | — |
| 10 | Voice replacement in `vtube-voice` | 1, 5 | — |

Stages 1 and 2 give the first useful result: a cleaned or pitched voice in Zoom on Linux.

## Open questions

- Is 10 ms the right block size for the socket, or does Godot's mix buffer force a larger one?
- Should lip-sync read the dry voice or the processed one? Default: dry.
