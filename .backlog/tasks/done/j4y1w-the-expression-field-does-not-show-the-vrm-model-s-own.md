---
id: j4y1w
title: The "Expression" field does not show the VRM model's own expressions
priority: medium
tags:
  - idea
links: []
metadata:
  schema: 2
  created: 2026-12-25T16:56:23Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/scene/avatar/avatar_face.gd
      - apps/vtube-studio/godot/scene/scene_registry.gd
    branch: scene-scripts-editor-plan
    commit: e64a1c23b1e1f55bb180860507b69466a11c5a53
  refs:
    - change:add-avatar-own-expressions-and-held-objects
---
The list of emotions is fixed: happy, angry, sad, relaxed, surprised. Models may have expressions of their own (a blush, tears, glasses), and they cannot be chosen in the inspector, an event or a script. A list from the loaded file is needed and, preferably, several expressions at the same time.
