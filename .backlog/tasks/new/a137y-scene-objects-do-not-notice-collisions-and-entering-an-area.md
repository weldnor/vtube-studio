---
id: a137y
title: 'Scene objects do not notice collisions and entering an area, like Area3D in Godot'
priority: low
tags:
  - idea
links: []
metadata:
  schema: 2
  created: 2026-12-25T13:21:41Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/scripting/script_host.gd
    branch: scene-scripts-editor-plan
    commit: 2c5c7ae3c9eee086de4db121014eaad7f9aa11da
  refs:
    - change:add-scene-timers-and-signals
---
There are signals, function calls and timers (the change add-scene-timers-and-signals), but a script does not learn that objects touched or that the head entered an area: it has to compute the distances itself in update().
