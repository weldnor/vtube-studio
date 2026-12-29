---
id: mq1f1
title: No glow and no depth of field
priority: low
tags:
  - idea
links: []
metadata:
  schema: 2
  created: 2026-12-25T16:56:23Z
  author: agent
  source:
    files:
      - openspec/changes/add-color-nodes/design.md
      - apps/vtube-studio/godot/scene/scene_registry.gd
    branch: scene-scripts-editor-plan
    commit: e64a1c23b1e1f55bb180860507b69466a11c5a53
  refs: []
---
The nodes and scene settings have no effects over the picture: glow and blur by depth. They are common in programs for 3D avatars. Glow is mentioned in design.md of add-color-nodes as an ordinary frame filter, but it is not implemented; depth of field is possible only inside the scene render.
