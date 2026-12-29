---
id: g5xbk
title: The test scene_editor.test_transparent_background fails now and then
priority: low
tags:
  - testing
links: []
metadata:
  schema: 2
  created: 2026-12-25T00:25:58Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/tests/test_scene_editor.gd
    branch: add-scene-editor
    commit: 035e963564c4951b65e5369f0494115e0bec123c
  refs: []
---
Once in five runs on 2026-12-25 the check "nothing old is left" got (0.306, 0.310, 0.326) instead of the background color. A possible cause, not checked: the test scene has snow, and a snowflake gets into the checked point (5, 5).
