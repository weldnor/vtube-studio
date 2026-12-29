---
id: wf665
title: Lua scripts of someone else's project run without permission and without a sandbox
priority: high
tags:
  - security
links: []
metadata:
  schema: 2
  created: 2026-12-24T21:57:30Z
  author: agent
  source:
    branch: add-node-frames
    commit: 92523cd2603ad3b2dfac33b4650bde52bcc989c6
  refs:
    - change:add-scene-scripts
---
The change add-scene-scripts puts security off on purpose: a script runs as soon as the project is opened. Needed before projects are given to other people: a question about permission that is stored outside the project, a sandbox without io, os, load and Godot objects, a memory limit, tests for bypassing it.
