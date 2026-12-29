---
id: acng2
title: 'No head occluder: the back of a 3D object is not hidden behind the head'
priority: medium
tags:
  - idea
links: []
metadata:
  schema: 2
  created: 2026-12-24T19:00:02Z
  author: agent
  source:
    files:
      - godot/nodes/head_object.gd
      - openspec/specs/scene-3d/spec.md
    branch: editor-redesign-snow
    commit: 01f9f37710c4fa11287c1ea017b149b575ea86c6
  refs:
    - change:fix-head-occlusion
---
HeadObject draws the whole model over the video, so the back of a hat is visible, and glasses with temples would look wrong. The requirement "Occlusion by the head" in the scene-3d spec is put off until after the MVP: it needs an invisible model of the head that writes only depth.
