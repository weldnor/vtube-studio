---
id: wmk2s
title: Helper processes on Windows are killed after a second instead of stopping by themselves
priority: low
tags: []
links: []
metadata:
  schema: 2
  created: 2026-12-30T13:28:44Z
  author: agent
  source:
    files:
      - apps/vtube-studio/python/packages/vtube-voice/src/vtube_voice/server.py
      - apps/vtube-studio/python/packages/vtube-hotkeys/src/vtube_hotkeys/server.py
    branch: main
    commit: 64cfe5236763d1db118a371b498b6885843bc087
  refs: []
---
On Windows a process that waits in socket.accept() does not run its signal handler, so CTRL_BREAK does nothing until a client comes. When Godot has closed its connection first, OnDemand.update waits 1 s and stop_all 3 s, then the process is killed ('did not stop in time'). Measured: vtube_voice with the roles voice and noise and vtube_hotkeys, always after the client left. Nothing is lost, but the launcher does not watch the other processes for this second. vtube_output waits with a timeout of 0.5 s in the main thread and accepts in another one, which works.
