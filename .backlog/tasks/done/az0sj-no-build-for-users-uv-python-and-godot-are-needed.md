---
id: az0sj
title: 'No build for users: uv, Python and Godot are needed'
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
      - openspec/specs/packaging/spec.md
      - scripts/ci.sh
      - .github/workflows/ci.yml
    branch: editor-redesign-snow
    commit: 01f9f37710c4fa11287c1ea017b149b575ea86c6
  refs:
    - change:add-single-binary
---
CI exports only the Godot part; the tracker, the output and the launcher run through uv. The requirement "Native builds for users" in the packaging spec: a build for Windows, macOS and Linux with Python inside. Without it only developers can run the application.
