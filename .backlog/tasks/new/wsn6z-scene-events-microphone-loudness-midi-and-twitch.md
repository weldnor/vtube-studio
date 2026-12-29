---
id: wsn6z
title: 'Scene events: microphone loudness, MIDI and Twitch'
priority: low
tags:
  - idea
links:
  - type: related
    id: d5rck
metadata:
  schema: 2
  created: 2026-12-24T22:15:19Z
  author: agent
  source:
    branch: add-node-frames
    commit: 92523cd2603ad3b2dfac33b4650bde52bcc989c6
  refs:
    - change:add-scene-events
    - change:add-hand-tracking
---
Not included in add-scene-events, although they are common in programs for VTube. Hand gestures are done in add-hand-tracking, voice channels in add-voice-lip-sync, but loudness cannot be the cause of an event yet. Twitch requires authorization. MIDI and Twitch can be connected with your own script through event.send from add-external-api.
