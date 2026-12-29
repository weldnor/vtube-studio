---
id: y9r2q
title: The test script_editor.test_the_log fails now and then
priority: medium
tags:
  - testing
links: []
metadata:
  schema: 2
  created: 2026-12-29T17:27:24Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/tests/test_script_editor.gd
    branch: merge-release-build
    commit: f215c6f636d41c7c0c05004c50c2e0ffe4f5f76c
  refs: []
---
The check "a new error" gets "Log" instead of "Log (1)": once in two runs on a clean main (f215c6f) and once in two runs with release-build merged, on 2026-12-29. The test waits until the entry is in app_log and reads the text of the button at once. A likely cause, not checked: the button is updated later; test_log.gd waits for the same text with until().
