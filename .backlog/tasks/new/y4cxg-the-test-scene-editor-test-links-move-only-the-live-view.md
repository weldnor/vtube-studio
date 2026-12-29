---
id: y4cxg
title: The test scene_editor.test_links_move_only_the_live_view fails now and then under load
priority: low
tags:
  - testing
links: []
metadata:
  schema: 2
  created: 2026-12-25T16:15:44Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/tests/test_scene_editor.gd
    branch: scene-scripts-editor-plan
    commit: b80f16b77f65ecca905d736920b639a85b593886
  refs: []
---
On 2026-12-25 it failed once in four runs of the suite: "the channels wait for the end of the drag: 0.0" and "without the link: 0.0". Three more Godot test suites were running at the same time. A possible cause, not checked: the test waits for a fixed number of frames, not for the value to change.
