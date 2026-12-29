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
`audio`, with a timestamp. vtube-output keeps a small jitter buffer and plays them with `sounddevice` (PortAudio) on Windows and macOS, and with `pw-cat` or
`pacat` on Linux, because PortAudio cannot choose a PipeWire sink by name and its Linux wheel has no library:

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
by default it is the measured video latency minus the audio latency, shown next to it.

Rejected: no delay (lips visibly lead the voice at 100 ms and more).

### 7. Privacy

The sound nodes open the microphone only while something that the user turned on needs it: the "Virtual microphone"
output, "Monitor", "Listen" of a "Sound preview", a "Sound recording", or a video recording with sound. The text
in `docs/avatars.md` and the setting changes from "not sent anywhere" to say exactly when the sound leaves the
application. Recording keeps its own switch (ksrnk).

### 8. Voice replacement is a separate change

A neural voice changer needs its own runtime, downloads and decisions, and nothing here depends on it: see
`add-voice-replacement`.

Rejected: keeping it as the last stage here (this change could not be finished without a GPU runtime).

### 9. Sound file, preview and recording nodes

Each has its button on the node and works at once, without an output or other settings. "Listen" and recording are
states of the session, not of the project, so an opened project never listens or records by itself. A take can become
a "Sound file" node, so effects are tuned on a phrase that repeats and not on a live voice.

Rejected: one global preview of "Voice output" (does not tell which effect spoils the sound); saving "Listen" in the
project (the microphone would open and the speakers could howl on opening it).

### 10. Links of parameters are only for sound nodes

Video nodes have no links to channels today, contrary to what this change assumed at first. The parameters of sound
nodes get them in the form that objects of scenes have. Rejected here: links for video nodes (a separate change).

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

## Licenses

- BlackHole: GPL-3.0. Not shipped or linked; the user installs it. Shipping it in the single-file build would bring
  GPL terms for that part.
- VB-CABLE: donationware. VB-Audio allows shipping the package as is if the user can see that it is a VB-Audio
  donationware application; professional deployments must buy licenses; A+B and C+D cannot be bundled. Plan: the
  user installs it, the docs link to VB-Audio.
- sounddevice and PortAudio: MIT.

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

Stages 1 and 2 give the first useful result: a cleaned or pitched voice in Zoom on Linux.

## Measured in stage 0

On Windows 11 with Godot 4.7.2, WASAPI at 48 kHz and a USB microphone. Linux is **not measured yet**: the same
script has to run there before these numbers are used for PipeWire.

- `AudioStreamMicrophone` in a muted bus gives the same samples as `get_input_frames` (correlation 1.00000,
  gain 1.0000). The capture works on a muted bus.
- Both read the microphone for 10 minutes: 28.80 million frames directly and 28.75 million from the bus, nothing
  discarded, no silence. `VoiceAnalyzer` can stay on `get_input_frames`.
- The bus is 43-47 ms behind `get_input_frames`, mostly the fixed delay inside `AudioStreamMicrophone`. The output
  latency that Godot reports is 10 ms, a mix step is 512 frames (10.7 ms). The delay of the microphone and its
  driver before that is not included: it needs an acoustic loop.
- So about 45 ms of the 60 ms target are gone before the socket. The mouth hears the voice 45 ms earlier than
  the listeners, which also gives the noise gate time to open.
- Every stall of the mixer makes the bus later for good: 47 ms became 137, 417 and 1097 ms after stalls of 100, 300
  and 700 ms. In the 10 minutes, with other tests running, 1.1 s of mixing was lost this way. The clocks differ by
  about 27 ppm besides that. `AudioGraphRunner` compares both readings, plays the microphone up to 0.3% faster
  to catch up, and starts its players anew above 60 ms.
- Stopping an `AudioStreamMicrophone` closes the input for `get_input_frames` too, and only after it has faded
  out. `Microphone` owns the input and opens it again.
- The project mixes at 44.1 kHz by default when the driver does not choose the rate, so the blocks are resampled.

## Open questions

- Is 10 ms the right block size for the socket, or does Godot's mix buffer force a larger one? Yes, 10 ms: the
  mix step is 10.7 ms with WASAPI, and blocks leave in portions of one or two, once per frame of the application.
- Should lip-sync read the dry voice or the processed one? Dry, from `get_input_frames`.
