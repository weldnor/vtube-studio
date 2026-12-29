---
id: r6hk4
title: Effects do not react to facial expressions
priority: low
tags:
  - idea
links: []
metadata:
  schema: 2
  created: 2026-12-24T19:00:03Z
  author: agent
  source:
    files:
      - python/packages/vtube-tracker/src/vtube_tracker/analysis.py
    branch: editor-redesign-snow
    commit: 01f9f37710c4fa11287c1ea017b149b575ea86c6
  refs:
    - change:add-scene-events
---
Face Landmarker can give blendshapes, but they are not turned on in PoseAnalyzer. Suggestion: pass them to Godot and start effects, for example, when the mouth is open. A new packet type or an extended pose will be needed.
