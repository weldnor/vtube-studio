---
id: sw4vs
title: 'A test interrupted by a script error counts as passed: test_inspector_of_every_type fails on the "Hand" object'
priority: high
tags:
  - bug
  - tests
links: []
metadata:
  schema: 2
  created: 2026-12-25T17:07:37Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/tests/run_tests.gd
      - apps/vtube-studio/godot/tests/test_scene_editor.gd
    branch: scene-scripts-editor-plan
    commit: e64a1c23b1e1f55bb180860507b69466a11c5a53
  refs: []
---
run_tests.gd looks only at failures. In scene_editor.test_inspector_of_every_type the objects dictionary has no hand type, which causes SCRIPT ERROR "Invalid access to property or key 'hand'"; the rest of the test does not run, and the output says "ok". Add hand to the test and count script errors as a failure.
