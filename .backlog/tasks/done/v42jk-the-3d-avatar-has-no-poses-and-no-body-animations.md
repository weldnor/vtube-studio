---
id: v42jk
title: The 3D avatar has no poses and no body animations
priority: medium
tags:
  - idea
links:
  - type: related
    id: r2qc8
  - type: related
    id: q0xfc
metadata:
  schema: 2
  created: 2026-12-25T16:55:00Z
  author: agent
  source:
    files:
      - openspec/changes/add-3d-avatars/proposal.md
    branch: scene-scripts-editor-plan
    commit: e64a1c23b1e1f55bb180860507b69466a11c5a53
  refs: []
---
The character's arms are always down, it cannot wave or sit. Poses and clips (for example, .vrma) are needed, started from an event or a script, with a smooth return to tracking. Related to r2qc8 (arms by tracking), but works without it too.
