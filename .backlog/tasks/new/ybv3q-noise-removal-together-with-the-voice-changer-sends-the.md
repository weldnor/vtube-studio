---
id: ybv3q
title: Noise removal together with the voice changer sends the sound to a process twice
priority: low
tags: []
links: []
metadata:
  schema: 2
  created: 2026-12-30T13:28:44Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/audio/detour.gd
      - apps/vtube-studio/godot/audio/audio_graph_runner.gd
    branch: main
    commit: 64cfe5236763d1db118a371b498b6885843bc087
  refs: []
---
Measured in the real application on Windows: 'Noise removal' alone makes the voice 115 ms later, OpenVoice V2 alone 339 ms, both 482 ms. The model of the noise needs 50 ms of this, so the second trip through a socket, a capture and the stock of the players costs most of the rest. When the two nodes are neighbours, one process could do both in one trip, but then the graph would behave differently from what it shows, see decision 3 in design.md of the change add-noise-removal.
