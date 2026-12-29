---
id: j8nfd
title: 'The mask is applied to a frame that is not its own, the background is visible in fast movements'
priority: medium
tags:
  - idea
links:
  - type: related
    id: vj81s
metadata:
  schema: 2
  created: 2026-12-24T19:00:02Z
  author: agent
  source:
    files:
      - godot/graph/session.gd
      - python/packages/vtube-tracker/src/vtube_tracker/tracker.py
      - openspec/specs/compositing/spec.md
    branch: editor-redesign-snow
    commit: 01f9f37710c4fa11287c1ea017b149b575ea86c6
  refs:
    - change:stabilize-person-mask
---
The tracker sends the video at once and the mask after the analysis; Session draws a frame with the last mask that came and does not compare frame_id. According to the check in design.md of add-mvp-blur-hat, when the mask is one frame late, a piece of the background is visible next to the hand, and the hand is cut off. The compositing spec allows this (the scenario "The mask lags behind") and will have to be changed. Suggestion: wait for the mask with the same frame_id with a time limit; the model takes 2.5-4 ms, the full latency by a preliminary measurement is 32-42 ms with a target of 100. Required for background replacement.
