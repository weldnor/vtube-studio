---
id: k9ncq
title: The size and FPS of the output cannot be changed in the editor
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
      - godot/editor/editor_screen.gd
      - godot/graph/project_model.gd
    branch: editor-redesign-snow
    commit: 01f9f37710c4fa11287c1ea017b149b575ea86c6
  refs:
    - change:improve-mask-and-format
---
The editor only shows the size and FPS under the preview; they have to be changed in the output field of the .vtube file. A setting in the interface is needed, with undo and with a warning when the output is on: with another size or FPS the virtual camera is reopened.
