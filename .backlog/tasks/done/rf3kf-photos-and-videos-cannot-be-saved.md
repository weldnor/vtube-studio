---
id: rf3kf
title: Photos and videos cannot be saved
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
      - openspec/changes/add-node-editor/proposal.md
      - godot/graph/node_registry.gd
    branch: editor-redesign-snow
    commit: 01f9f37710c4fa11287c1ea017b149b575ea86c6
  refs:
    - change:add-color-nodes
    - change:add-photo-and-video
---
Color correction is done in add-color-nodes (the Color correction and LUT nodes). Saving photos and videos is left; the switches of the outputs are independent, so recording can be turned on without touching the virtual camera. An encoder and a place to store the files have to be chosen.
