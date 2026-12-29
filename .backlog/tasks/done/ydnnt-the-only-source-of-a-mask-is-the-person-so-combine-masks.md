---
id: ydnnt
title: 'The only source of a mask is the person, so "Combine masks" has almost nothing to combine'
priority: low
tags:
  - idea
links: []
metadata:
  schema: 2
  created: 2026-12-25T00:25:58Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/nodes/mask_logic.gd
    branch: add-scene-editor
    commit: 035e963564c4951b65e5369f0494115e0bec123c
  refs:
    - change:add-mask-logic-and-previews
    - change:improve-mask-and-format
---
Only "Person mask" gives a mask, and "And", "Or", "Subtract" and "Xor" make sense only for the person and its inversion. Suggestion: mask sources such as a shape (rectangle, oval, gradient), the transparency of a picture and a color (chroma key).
