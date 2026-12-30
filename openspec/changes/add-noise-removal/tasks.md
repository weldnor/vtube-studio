# Tasks

## 1. The model

- [x] 1.1 `denoise.py` in `vtube-voice`: DPDFNet as a stream of 48 kHz with the overlap, the aligned dry sound and "Amount". Check: tests with a fake network that every sample comes out once and in order for blocks of any size, that an amount of 0 gives the same samples 50 ms later, and that a change of the amount makes no jump.
- [x] 1.2 The file in `files.py` with its revision, size and checksum, and names of unfinished files for each role. Check: a test that two stores in one folder download the runtime at the same time and both get it whole; the present tests of the downloads pass.
- [x] 1.3 Measure the words again through the stream of 1.1, with the phrases and the sounds of design.md, before and after OpenVoice V2. Check: the numbers are in design.md, and clean speech has at most 2 points more wrong words than without the model.
- [ ] 1.4 Listen to and measure 8-10 recordings of a user: near, from the usual distance, with keys, a mouse and a mug. Needs recordings of the user, made with "Sound recording" right after "Microphone"; they stay on this computer. Check: the numbers are in design.md. If words get lost that are clear without the model, stop and decide with the user. **Skipped on 2026-12-30: the user decided to go on without these recordings.**

## 2. Room for a second process

- [x] 2.1 `ProcessLink` out of `VoiceLink`, without a change of behaviour. Check: `test_voice_changer.gd` passes unchanged.
- [x] 2.2 `Detour` out of `AudioGraphRunner`, without a change of behaviour. Check: `test_voice_changer.gd`, `test_audio_graph.gd` and `test_sound_show.gd` pass unchanged.
- [x] 2.3 Ends of detours that hear each other, and the latency as a sum. Check: tests with two fake processes of known latency, in both orders and with one of them passing; the time of the blocks counts both.
- [x] 2.4 `--role` of `vtube-voice` with `NoiseEngine`: consent, download, start, working, too slow, failed. Check: tests with a fake model for each state, and that the role "voice" works as before.
- [x] 2.5 The launcher runs the second process on demand, with `--noise-port` and `--noise-request`. Check: a test of the launcher that it starts with the request file and ends without it; the test of the bundle passes.

## 3. The node

- [x] 3.1 `DenoiseLink` and "Noise removal" (`AudioDenoise`) in `NodeRegistry`: "audio" in and out, "Amount", at most one in a project; the sound goes through unchanged in every state except "working". Check: graph tests with a fake process for each state, for a process that ends in a call, for a muted node and for a node before "Voice changer" with "Try it".
- [x] 3.2 The panel: the state, the size and "Download", the progress, "Try again", the latency, "The noise is not removed." Shared with `VoicePanel` where it is the same. Check: editor tests of the texts and the buttons in each state.
- [x] 3.3 `docs/voice.md`: the node, when to use "Noise gate" instead, the order of the nodes, the size, the license, the delay, and that echo and singing are not for it. Check: review against spec.md; the names in the docs are those of the interface.
- [x] 3.4 Measure in the real application on Windows: the latency alone and with OpenVoice V2, the processor, and the FPS of the virtual camera at 1280x720. Check: the numbers are in design.md and the docs, and the FPS is at most 1 lower than without the node.
- [x] 3.5 Linux: measure the time of a step and the start there. Check: the numbers are in design.md and the node is offered there, or design.md says why not.

## 4. Together

- [x] 4.1 In the running application: keys, a mouse and a mug in pauses and under speech, with and without "Voice changer", recorded before and after the node. Check: the sounds in pauses are at least 30 dB quieter, and the recording has no "voice" from a knock in a pause.
- [ ] 4.2 All tests and linters of the repository, as in its CI. Check: they pass. **Open on 2026-12-30: all pass except `script_editor.test_the_log`, which fails on a clean HEAD too (backlog `y9r2q`); the export was not run, there are no export templates here.**

## Workflow follow-up

- Update the backlog task `tbmas` with the result of 4.1: close it, or keep it for the detection of speech inside of "Voice changer".
- Archive `add-virtual-microphone` and `add-voice-replacement` before this change.
