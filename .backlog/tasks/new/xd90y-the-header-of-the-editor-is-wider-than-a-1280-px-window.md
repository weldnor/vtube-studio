---
id: xd90y
title: The header of the editor is wider than a 1280 px window when there are unsaved changes
priority: medium
tags:
  - bug
links: []
metadata:
  schema: 2
  created: 2026-12-25T12:41:28Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/editor/editor_screen.gd
    branch: scene-scripts-editor-plan
    commit: 2c5c7ae3c9eee086de4db121014eaad7f9aa11da
  refs: []
---
On the "Pipeline" tab with the label "Unsaved changes" the minimum width of EditorScreen is 1346 px in a 1280 window (measured in the change add-scene-events, with a short project name; a long one adds more). The right panel and "Start all" go beyond the edge of the window. Before the "Events" tab the label did not fit either. Possible ways out: move the graph buttons from the header to the graph itself, or trim the name and the label.
