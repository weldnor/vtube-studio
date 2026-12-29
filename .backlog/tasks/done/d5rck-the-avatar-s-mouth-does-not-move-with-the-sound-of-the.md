---
id: d5rck
title: The avatar's mouth does not move with the sound of the microphone
priority: medium
tags:
  - idea
links:
  - type: related
    id: wsn6z
  - type: related
    id: a00sy
metadata:
  schema: 2
  created: 2026-12-25T16:54:59Z
  author: agent
  source:
    files:
      - openspec/changes/add-3d-avatars/proposal.md
    branch: scene-scripts-editor-plan
    commit: e64a1c23b1e1f55bb180860507b69466a11c5a53
  refs:
    - change:add-voice-lip-sync
---
The mouth follows only the camera: in bad light, with a hand at the face or when the face is lost, the character talks with a closed mouth. Channels for loudness and vowels are needed, and mixing with mouth_open. In add-3d-avatars, moving the mouth by sound is put off. Related to wsn6z: there the microphone is needed as the cause of an event.
