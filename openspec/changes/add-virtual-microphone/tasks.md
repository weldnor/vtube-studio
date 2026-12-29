# Tasks

## 0. Spike (Linux)
- [ ] 0.1 Play `AudioStreamMicrophone` into a muted bus and read it back with `AudioEffectCapture`. Check: a test scene writes the captured sound to a WAV that matches the microphone.
- [ ] 0.2 Run `VoiceAnalyzer` on `get_input_frames` at the same time. Check: both get sound for 10 minutes; if not, record that the analyzer must read from the capture.
- [ ] 0.3 Measure microphone-to-capture latency at the default mix buffer. Check: the numbers go into this design.md.

## 1. Audio graph (stage 1)
- [x] 1.1 Port type `audio` with its own color in `node_registry.gd` and `node_view.gd`. Check: an editor test refuses an `audio`→`video` link.
- [x] 1.2 Nodes "Microphone", "Voice output", "Mix". Check: graph tests load a project with them and save it unchanged.
- [x] 1.3 `AudioGraphRunner` that builds buses from the graph and rebuilds them on change. Check: a test swaps an effect and the capture has no gap over 100 ms.
- [x] 1.4 "Monitor" switch, off by default, with the feedback warning. Check: editor test.
- [x] 1.5 Lip-sync from the dry sound while the graph runs. Check: `test_voice.gd` gives the same channels with and without pitch shift.
- [ ] 1.6 Node "Sound file" with a play button, volume, loop and dropping on "Pipeline". Check: an editor test drops a file and a sound test hears it.
- [ ] 1.7 Node "Sound preview" with a waveform and "Listen". Check: a test listens in the middle of a chain and no packet is sent.
- [ ] 1.8 Node "Sound recording" with "Use as a Sound file". Check: a test records a tone, reads the WAV and gets the new node.

## 2. Virtual microphone on Linux (stage 2)
- [x] 2.1 Packet type `audio` in `vtube-protocol` and `bridge/protocol.gd`. Check: round-trip tests on both sides.
- [x] 2.2 `sounddevice` sink with a jitter buffer in vtube-output. Check: unit test with a fake device: no underruns at a steady feed.
- [ ] 2.3 PipeWire device "vtube-studio microphone", removed on exit; PulseAudio fallback. Check: `pactl list sources short` shows it while on and not after exit; Zoom in Chrome hears the voice.
- [x] 2.4 Clock drift correction. Check: a test with a 0.1% faster device keeps the buffer within its target for an hour of simulated time.
- [x] 2.5 The output in the "Outputs" list and its errors. Check: without PipeWire tools the error names what to install.

## 3. Windows and macOS (stage 3)
- [ ] 3.1 Find VB-CABLE by its device names and write to "CABLE Input". Check: manual check in Zoom on Windows (n6kca).
- [ ] 3.2 Find BlackHole 2ch. Check: manual check in Zoom on macOS (n6kca).
- [x] 3.3 Installation docs for both, with the license notes. Check: review of `docs/installation.md`.

## 4. Effect nodes (stage 4)
- [ ] 4.1 Noise gate on the floor of `VoiceAnalyzer`. Check: room noise is silent and speech passes in a recorded test.
- [x] 4.2 Nodes on built-in effects (EQ, filters, compressor, limiter, reverb, delay, chorus, distortion, pitch shift). Check: a test per node that its parameters reach the Godot effect.
- [x] 4.3 Linkable parameters. Check: a test links "Semitones" to a channel and the effect follows it.

## 5. Sync and privacy (stage 5)
- [ ] 5.1 "Audio delay" with the measured default. Check: with a clap test the sound and the picture in a Zoom recording differ by less than 40 ms.
- [x] 5.2 Microphone opens only while the output or "Monitor" is on; docs and the setting text updated. Check: test that no audio packet is sent while both are off; review of `docs/avatars.md` and `docs/settings.md`.

## 6. Related backlog stages
- [x] 6.1 Voice loudness as the cause of an event (wsn6z). Check: an event test fires on loud speech.
- [x] 6.2 Sounds from events and Lua into "Mix" (khgm9). Check: an event plays a sound that the virtual microphone carries.
- [x] 6.3 Recording with sound from the same blocks (ksrnk). Check: the MP4 has an audio track in sync within 40 ms.

## 7. Own DSP (stage 9)
- [ ] 7.1 GDExtension (Rust or C++) with formant shift and a robot effect, built for the three systems in CI. Check: the release build contains it and the nodes work on each system.
