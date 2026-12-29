---
id: ksrnk
title: Video is recorded without sound
priority: medium
tags:
  - idea
links: []
metadata:
  schema: 2
  created: 2026-12-25T18:37:03Z
  author: agent
  source:
    files:
      - apps/vtube-studio/python/packages/vtube-output/src/vtube_output/recording.py
    branch: main
    commit: 1102390515e58a3e07ed2e39db8a65c1d40572f3
  refs:
    - change:add-photo-and-video
---
"Record" writes an MP4 without sound. The microphone is now listened to only for the character's mouth, and the setting promises that the sound is not recorded. A separate switch, passing the sound from Godot to vtube-output and synchronization with the frames are needed.
