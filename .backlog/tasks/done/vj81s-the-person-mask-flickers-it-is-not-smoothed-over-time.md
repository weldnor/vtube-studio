---
id: vj81s
title: 'The person mask flickers: it is not smoothed over time'
priority: medium
tags: []
links:
  - type: related
    id: j8nfd
metadata:
  schema: 2
  created: 2026-12-24T23:19:43Z
  author: agent
  source:
    files:
      - apps/vtube-studio/python/packages/vtube-tracker/src/vtube_tracker/analysis.py
      - apps/vtube-studio/godot/nodes/person_mask.gd
    branch: add-scene-editor
    commit: 035e963564c4951b65e5369f0494115e0bec123c
  refs:
    - change:stabilize-person-mask
---
The user sees periodic flicker of the background. MaskAnalyzer gives the mask of every frame independently, PersonMask applies it as is. A measurement on three recordings (mask 256x144, trembling of the edge in still places): adaptive smoothing in the tracker (the weight of the new frame is 0.2 for a change up to 0.1 and up to 1.0 for a change from 0.35, the change is blurred over neighbors) reduces the trembling 1.5-2 times on clean video and 2.4-3.7 times with added noise; the difference from selfie_multiclass_256x256 grows by 0-7 %. A simple EMA lags noticeably more in motion. The second cause of the flicker is a mask that belongs to another frame, see j8nfd: in a measurement at 60 Hz, 5 % of the frames got an old mask, at 165 Hz 49 %; the right mask came after 4-6 ms, 11 ms at most.
