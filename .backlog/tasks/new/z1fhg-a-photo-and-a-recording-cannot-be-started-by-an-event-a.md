---
id: z1fhg
title: 'A photo and a recording cannot be started by an event, a script or through MCP'
priority: low
tags:
  - idea
links: []
metadata:
  schema: 2
  created: 2026-12-25T18:37:03Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/graph/event_registry.gd
    branch: main
    commit: 1102390515e58a3e07ed2e39db8a65c1d40572f3
  refs:
    - change:add-photo-and-video
---
"Take photo" and "Record" exist only as buttons on the "Pipeline" tab. For a photo, a gesture or a global key with a countdown would be handy: there are no such actions among the actions of events (EventRegistry.ACTIONS).
