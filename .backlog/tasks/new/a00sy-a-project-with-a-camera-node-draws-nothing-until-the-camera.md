---
id: a00sy
title: A project with a Camera node draws nothing until the camera sends the first frame
priority: medium
tags:
  - bug
links:
  - type: related
    id: d5rck
metadata:
  schema: 2
  created: 2026-12-25T17:18:53Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/graph/live_graph.gd
    branch: scene-scripts-editor-plan
    commit: e64a1c23b1e1f55bb180860507b69466a11c5a53
  refs: []
---
LiveGraph._can_draw waits for the first video even if the scene shows only an avatar on a colored background. If there is no camera or it is busy from the very start, the character does not appear and the mouth does not move with the microphone until the Camera node is deleted. Session._goes_on_alone is meant for a camera that went silent later.
