---
id: h1xgs
title: Faint room noise in pauses comes out of OpenVoice V2 as an 86 Hz buzz
priority: medium
tags: []
links: []
metadata:
  schema: 2
  created: 2026-12-29T17:36:11Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/audio/audio_graph_runner.gd
      - apps/vtube-studio/godot/audio/noise_gate.gd
      - apps/vtube-studio/python/packages/vtube-voice/src/vtube_voice/engine.py
    branch: main
    commit: 64cfe5236763d1db118a371b498b6885843bc087
  refs: []
---
Faint noise that reaches OpenVoice V2 in a pause comes out as a comb of harmonics at 86.18 Hz, which matches the frame rate of the model (22050 / 256 = 86.13 Hz). Measured in WAV files of a Sound recording node after Voice changer, Equalizer and Limiter: about -34 dB in pauses with a soft Noise gate, about -50 dB with a reduction of -80 dB. With digital silence at the input the model itself gives only about -86 dB, so silence is not the cause. A Noise gate after the Voice changer is not a remedy: audio_graph_runner.gd drives every gate from the analyzer of the live microphone, while the changed voice is about 0.4 s late, so the gate would cut the ends of words. Users with a noisy computer hear a sharp background sound between phrases.
