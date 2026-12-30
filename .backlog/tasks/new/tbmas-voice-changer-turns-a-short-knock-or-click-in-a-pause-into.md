---
id: tbmas
title: Voice changer turns a short knock or click in a pause into a sound of a voice
priority: low
tags: []
links: []
metadata:
  schema: 2
  created: 2026-12-30T12:32:53Z
  author: agent
  source:
    files:
      - apps/vtube-studio/python/packages/vtube-voice/src/vtube_voice/clean.py
    branch: main
    commit: 64cfe5236763d1db118a371b498b6885843bc087
  refs: []
---
Seen in a recording of a user who was silent: Microphone -> Noise gate -> Voice changer (OpenVoice V2, strength 1) -> Sound recording. 20 s are fully silent except for two bursts of 0.2-0.3 s with a tone of 202 Hz and harmonics, peak -12.6 dBFS. What was heard by the microphone is not known. Artificial noise bursts through the same Stream do alike: 100-250 ms give a tone of 180-200 Hz at a peak of -7 to -10 dB. Cleaner opens for a single loud frame of 20 ms, and the Noise gate opens by level too. A trial that opened only for 4 loud frames of 9 silenced bursts of 25 and 60 ms, and on 17 recordings of speech cut nearly only pauses (4% of the open frames, mostly 20-45 dB under the voice), but bursts of 100 ms and more still pass. These need to be told from speech by something else than loudness, for example a voice activity model.

Measured with Silero VAD (MIT, 2.2 MB, ONNX, 0.7% of real time on one thread) as a second condition next to the loudness, open 200 ms before and after speech, threshold 0.5. Sounds of ESC-50, 10 clips each, as loud as half of a voice; loud frames that pass: keyboard, mouse, can and breaking glass 100% now -> 0%, knocks on a door 100% -> 12%, breathing 100% -> 9%, coughing 100% -> 54%. Loud frames of speech that are cut: clean 0.7% (worst phrase 5.8%), with echo and noise 1.2%, but 13% on the one real recording of a user (7% at a threshold of 0.3): why is not known, so it needs more real recordings. The VAD does not help with noise during speech; DPDFNet 48 kHz (Apache-2.0) takes 60 dB off the same sounds in pauses, but was not measured on them under speech.

With the node "Noise removal" (DPDFNet, change add-noise-removal) before "Voice changer" the same sounds in pauses are silent: a knock was -25 dB and breaking glass -20 dB after OpenVoice V2 without it. The task stays for those who do not use that node.
