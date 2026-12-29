---
id: nfnd9
title: No output with a transparent background for OBS
priority: medium
tags:
  - idea
links: []
metadata:
  schema: 2
  created: 2026-12-25T16:54:59Z
  author: agent
  source:
    files:
      - README.md
      - openspec/project.md
    branch: scene-scripts-editor-plan
    commit: e64a1c23b1e1f55bb180860507b69466a11c5a53
  refs:
    - change:add-transparent-output
---
On a stream an avatar is put over the game. The virtual camera gets RGB, transparent places of the scene come out black, so now a plain background and a chroma key in OBS are needed. Options: Spout (Windows), Syphon (macOS), a transparent window for capture.
