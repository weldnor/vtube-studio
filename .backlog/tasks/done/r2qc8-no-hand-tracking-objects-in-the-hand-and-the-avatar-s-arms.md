---
id: r2qc8
title: 'No hand tracking: objects in the hand and the avatar''s arms'
priority: low
tags:
  - idea
links:
  - type: related
    id: v42jk
  - type: related
    id: r6e3e
metadata:
  schema: 2
  created: 2026-12-25T13:54:23Z
  author: agent
  source:
    branch: scene-scripts-editor-plan
    commit: 2c5c7ae3c9eee086de4db121014eaad7f9aa11da
  refs:
    - change:add-tracking-channels
    - change:add-3d-avatars
    - change:add-hand-tracking
    - change:add-avatar-arms
---
On top of the channels from add-tracking-channels, the places left_hand and right_hand and a choice of the point in the Head object are needed. A second MediaPipe model (Hand or Holistic Landmarker) and a new measurement of latency will be required. Depth from one camera is inaccurate: the position of the hand is enough for an object in the hand, the arms of a 3D avatar need computed elbows.
