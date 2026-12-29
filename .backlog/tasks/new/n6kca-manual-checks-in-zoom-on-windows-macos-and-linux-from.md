---
id: n6kca
title: 'Manual checks in Zoom on Windows, macOS and Linux from archived changes have not been done'
priority: medium
tags:
  - testing
links: []
metadata:
  schema: 2
  created: 2026-12-24T22:23:12Z
  author: agent
  source:
    branch: main
    commit: 649abcc9bae07a68602ef83d9b3b26299175c6c4
  refs:
    - change:add-mvp-blur-hat
    - change:add-node-editor
    - change:add-3d-scene
    - change:add-node-frames
    - change:add-hand-tracking
    - change:add-scene-events
    - change:add-color-nodes
    - change:add-single-binary
---
The changes were archived with unchecked checks, the full text is in tasks.md in openspec/changes/archive.
add-mvp-blur-hat: 3.1 the list and opening of the camera on every OS; 6.1 the last frame in Zoom when Godot crashes; 9.1 end-to-end check on Linux; 9.2 Windows and macOS with OBS.
add-node-editor: 4.6 saving and recovery after a crash; 4.7 switching projects while outputs are on; 5.1 return of the project and the outputs after Godot goes down; 6.1 building a project with the mouse on three systems.
add-3d-scene: 5.2 a Christmas tree behind the person and a hat on three systems.
add-node-frames: 1.5 editing frames does not interrupt the video.
Archived on 2026-12-29:
add-3d-avatars: 1.1 export from ci.sh; 1.2 loading VRM on macOS and Linux; 6.2 live camera on three systems.
add-app-settings: 4.1 scale, choice of the camera, two virtual cameras on Windows, ports after a restart.
add-avatar-arms: 3.1 a wave, gestures, a hand at the face. add-avatar-own-expressions-and-held-objects: 4.1 an own expression and an object in the hand.
add-blend-node: 6.2 background replacement and a standby image in a call. add-mask-logic-and-previews: 3.3 editing the graph on the air.
add-color-nodes: 1.4 chroma key and 2.2 eyedropper on recorded video; 3.2 measuring the time of the nodes; 3.3 Zoom on three systems.
add-hand-tracking: 7.2 measuring the mask, the face and the hands together; 7.3–7.7 accuracy, channels, gestures, the "Hand" object; 7.8 three systems.
add-photo-and-video: 4.2 files and "Open folder". improve-mask-and-format: 4.2 the edge of the mask and a change of format.
add-scene-events: 1.1 global keys on macOS, X11, Wayland and in the build; 1.2 thresholds of expressions on a live camera; 4.3 README on a clean system; 6.1 p95 of events 0.8–2 ms is above the target of 0.5 ms; 6.2 three systems.
add-scene-scripts: 1.1 the Lua addon on macOS and Linux; 3.2 editing a script on the air. add-scene-timers-and-signals: 5 on the air on three systems.
add-single-binary: 2.3 the build on Windows and macOS; 2.4 Zoom on three systems.
add-tracking-channels: 6.2 the template in Zoom. add-voice-lip-sync: 3.1 a live voice; 3.2 microphone permission in the macOS build.
add-transparent-output: 4.2 OBS on three systems; 4.3 measuring 1920×1080 together with the virtual camera.
fix-head-occlusion: 3 a hat with turns and tilts. merge-preview-and-output: 4.3 a version 4 project and the mirrors.
