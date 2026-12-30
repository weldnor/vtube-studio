---
id: rn40w
title: Sound tests fail on Windows with the Dummy audio driver that CI uses
priority: low
tags: []
links: []
metadata:
  schema: 2
  created: 2026-12-30T13:43:14Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/tests/test_voice_changer.gd
      - apps/vtube-studio/godot/tests/test_audio_graph.gd
      - apps/vtube-studio/godot/tests/test_noise_removal.gd
    branch: main
    commit: 64cfe5236763d1db118a371b498b6885843bc087
  refs: []
---
With --audio-driver Dummy on Windows 1 test of voice_changer, 2 of audio_graph and 1 of noise_removal fail on levels and timing. With the real driver on Windows, and with Dummy on Linux (Ubuntu in WSL 2, --headless), all three suites pass. The first three failed before the change add-noise-removal too. A likely cause, not checked: the coarse timer of the Dummy driver on Windows.
