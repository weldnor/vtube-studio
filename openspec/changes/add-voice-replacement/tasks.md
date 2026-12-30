# Tasks

## 1. Decisions
- [x] 1.1 Compare the models and the runtimes: Russian and English speech, latency, size. Check: the numbers and the choice are in design.md.
- [x] 1.2 Decide about the downloads, the voices and the delay of the virtual camera. Check: no open questions are left in design.md.

## 2. Voice changer
- [x] 2.1 `vtube-voice`: a local socket and one interface for the models. Check: a test with a fake model gets every sample once and in order.
- [x] 2.2 OpenVoice V2 behind it. Check: the words are as clear as in task 1.1, with the profile of the user learnt from the first seconds, and a test that the output is silent until then.
- [x] 2.3 MeanVC2 behind it. Check: the words are as clear as in task 1.1, and its latency is in design.md.
- [x] 2.4 "Automatic" and the choice by hand. Check: tests with a fast, a slow and a missing GPU, and that the model does not change by itself while it works.
- [x] 2.5 Download of the runtime and of the models that are used after consent, with checksums. Check: tests with a local server for a good, a damaged and an interrupted file.
- [x] 2.6 "Video delay" of the virtual camera. Check: a test with a fake camera gets the frames later by the delay and in order.
- [x] 2.7 "Voice changer" node: capture, conversion, playback, and the voice unchanged when it cannot work. Check: graph tests with a fake process; the FPS with the real one is in design.md.
- [x] 2.8 Constant sound ports: the marks in `NodeRegistry`, the check of links, the reason of a refusal, the dashed link. Check: tests that a file goes into an effect and into "sample", and that a microphone and an effect do not go into "sample".
- [x] 2.9 The voice from the file at "sample", with a check of the recording and its numbers kept by checksum. Check: tests with a good, a short, a long, a silent, a replaced and a missing file, for both models; the likeness with 5, 10 and 30 seconds of speech is in design.md.
- [x] 2.10 "Try it". Check: a test that nothing is sent to an output.
- [x] 2.11 Latency shown, the delay rule and its button. Check: test with a fake 250 ms converter.
- [x] 2.12 Linux and macOS: measure MeanVC2 on the processor, and CUDA and CoreML for OpenVoice V2. What is not measured is not offered. Check: the numbers or the decision are in design.md.
- [x] 2.13 Docs: how to make a sample, consent, sizes, the delay and the limits. Check: review of `docs/voice.md`.
- [x] 2.14 The export names the samples of voices. Check: tests of a project with a sample and with a "Sound file" that is only played.
- [x] 2.15 Silent pauses and an even loudness around the models. Check: tests that pauses are silent and words are whole; the measurement with OpenVoice V2 is in design.md.
