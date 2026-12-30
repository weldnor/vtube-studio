---
id: d7e9n
title: The test of the sound nodes leaves recordings in the user's Videos folder
priority: low
tags: []
links: []
metadata:
  schema: 2
  created: 2026-12-29T22:30:15Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/tests/test_app.gd
    branch: main
    commit: 64cfe5236763d1db118a371b498b6885843bc087
  refs: []
---
test_app.test_sound_nodes_play_listen_and_record records with the default captures folder, so every run leaves three files 'Sounds <date>.wav' in Videos/vtube-studio of the developer. Seen after three local runs: nine files. The test should set the captures folder to its temporary one.
