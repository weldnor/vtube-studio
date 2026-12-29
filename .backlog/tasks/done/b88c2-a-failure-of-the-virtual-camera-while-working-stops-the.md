---
id: b88c2
title: 'A failure of the virtual camera while working stops the output forever, and the interface shows that it is on'
priority: high
tags: []
links: []
metadata:
  schema: 2
  created: 2026-12-24T20:21:26Z
  author: agent
  source:
    files:
      - apps/vtube-studio/python/packages/vtube-output/src/vtube_output/output.py
      - apps/vtube-studio/godot/graph/session.gd
    branch: editor-redesign-snow
    commit: 56d1017346f07dbc3f5c550c6c49f68285966792
  refs:
    - commit:2189a7a
    - change:fix-silent-failures
---
Channel._run does not catch exceptions from sink.send (nor any except OutputError from create_sink). The thread of the channel ends, the error message does not go to Godot, is_open stays True, so Session keeps the state ON. Turning the output off and on does not help: the channel stays in Output._channels, and nobody handles request; the process has to be restarted. Reproduced with a fake Sink whose send raises RuntimeError on the sixth frame: the thread is dead, after close and open no new Sink is created, there are no answers. Suggestion: catch the exception in _run, send error with the id of the output and let the thread wait for the next open. A similar failure in the analysis is described in gd1kw.
