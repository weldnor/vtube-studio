---
id: s58ac
title: Echo of the room makes OpenVoice V2 lose words that are clear before the conversion
priority: medium
tags: []
links: []
metadata:
  schema: 2
  created: 2026-12-30T07:56:18Z
  author: agent
  source:
    files:
      - apps/vtube-studio/python/packages/vtube-voice/src/vtube_voice/clean.py
      - apps/vtube-studio/python/packages/vtube-voice/src/vtube_voice/openvoice.py
      - openspec/changes/add-voice-replacement/design.md
    branch: main
    commit: 64cfe5236763d1db118a371b498b6885843bc087
  refs: []
---
Measured with 8 Russian FLEURS phrases x 2 target voices at strength 100%, wrong words by Whisper large-v3-turbo: clean 9%, quiet (-40 dB) 9%, noise 9%, simulated room echo (RT60 0.45 s, reflections as loud as the direct sound) 30%, echo 5 dB stronger 49%. The same sources before the conversion: 6-8%. A user far from the microphone may therefore not be understood; this may explain the lost recording in section 7 of design.md, but its echo was not measured. Lower strength helps little (echo + noise + quiet: 37% at 100%, 24% at 50%, less like the sample). Echo removal before the model, same two conditions (echo + noise + quiet / strong echo): nothing 37/49%, WPE over the whole phrase 20/33%, online WPE (12 taps, delay 3, alpha 0.995, not tuned) 26/46%, DPDFNet 48 kHz 31/47%, GTCRN 33/53%, DPDFNet8 38/78%. Clean speech stays at 8-12%. On the one real recording of a user (4 s) online WPE was worse, so it needs real recordings. One simulated room only. The node and docs/voice.md could also tell the user to sit closer to the microphone.
