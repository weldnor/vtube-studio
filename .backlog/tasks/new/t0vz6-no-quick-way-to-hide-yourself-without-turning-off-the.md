---
id: t0vz6
title: No quick way to hide yourself without turning off the virtual camera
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
      - godot/graph/session.gd
    branch: editor-redesign-snow
    commit: 01f9f37710c4fa11287c1ea017b149b575ea86c6
  refs: []
---
During a call you can only turn off the output, and then the virtual camera closes. Suggestion: a "Hide me" button with a keyboard shortcut that sends a standby image or a strongly blurred whole frame to the output, while the camera in Zoom stays open.
