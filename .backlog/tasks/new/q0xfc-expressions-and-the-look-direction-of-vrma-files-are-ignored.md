---
id: q0xfc
title: Expressions and the look direction of .vrma files are ignored
priority: low
tags:
  - idea
links:
  - type: related
    id: v42jk
metadata:
  schema: 2
  created: 2026-12-29T14:47:48Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/scene/avatar/avatar_motion.gd
    branch: claude/project-thread-if94b2
    commit: 2eb3e7dd79bc8888f65294fcc7bec182635a0f76
  refs: []
---
VRM Animation files can animate expressions and the look direction besides bones (VRMC_vrm_animation: expressions, lookAt). AvatarMotion reads only the humanoid bones, so a dance with a smile plays without the smile. They have to be mixed with the expressions of the tracking and the expression field.
