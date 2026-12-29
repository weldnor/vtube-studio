---
id: r6e3e
title: An object cannot be put into the hand of a 3D avatar
priority: low
tags:
  - idea
links:
  - type: related
    id: r2qc8
metadata:
  schema: 2
  created: 2026-12-25T17:49:58Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/scene/scene_registry.gd
    branch: scene-scripts-editor-plan
    commit: f8b00914e5191713c6563ddc2a8b19f76cc28c08
  refs:
    - change:add-avatar-arms
    - change:add-avatar-own-expressions-and-held-objects
---
The avatar's arms move (add-avatar-arms), but the "Hand" object is allowed only inside "Webcam". Inside "Avatar" it could follow the hand bone, as "Head" follows the head: check_parent, the place of the palm in AvatarArm and the behavior when the arm is down are needed.
