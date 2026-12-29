---
id: khgm9
title: An event or a script cannot play a sound
priority: medium
tags:
  - idea
links: []
metadata:
  schema: 2
  created: 2026-12-25T16:56:23Z
  author: agent
  source:
    files:
      - openspec/changes/add-scene-events/proposal.md
      - openspec/changes/add-scene-scripts/proposal.md
    branch: scene-scripts-editor-plan
    commit: e64a1c23b1e1f55bb180860507b69466a11c5a53
  refs: []
---
There is no sound playback among the actions of events and the Lua functions, while reactions on a stream (a reward, a gesture, a key) usually need a sound. An action with a sound file from the project folder and a volume is needed, and a function in the script. It has to be decided where the sound goes: the virtual camera does not carry it, OBS can take the sound of the application or of the system.
