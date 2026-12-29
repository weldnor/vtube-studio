---
id: e9scc
title: 'No background replacement, and no segmentation model is chosen for it'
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
      - openspec/specs/compositing/spec.md
      - openspec/changes/add-mvp-blur-hat/design.md
      - python/packages/vtube-tracker/src/vtube_tracker/models.py
    branch: editor-redesign-snow
    commit: 01f9f37710c4fa11287c1ea017b149b575ea86c6
  refs:
    - change:add-blend-node
    - change:improve-mask-and-format
---
The mode is in the compositing spec (after the MVP): a picture, a color or a 3D scene. The main risk is the model: according to the check in design.md of add-mvp-blur-hat, the current one cuts off fingers and strands of hair, and selfie_multiclass_256x256 takes 95-125 ms on the CPU. Start with a comparison of models. A mask from the same frame is needed too, there is a separate task for that.
