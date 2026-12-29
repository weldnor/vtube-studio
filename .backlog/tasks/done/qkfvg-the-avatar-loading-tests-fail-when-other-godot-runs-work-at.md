---
id: qkfvg
title: The avatar loading tests fail when other Godot runs work at the same time
priority: low
tags:
  - tests
links: []
metadata:
  schema: 2
  created: 2026-12-25T17:22:00Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/tests/test_avatar_app.gd
      - apps/vtube-studio/godot/tests/test_avatars.gd
    branch: scene-scripts-editor-plan
    commit: e64a1c23b1e1f55bb180860507b69466a11c5a53
  refs:
    - change:add-avatar-own-expressions-and-held-objects
---
With four parallel runs, avatar_app.test_video_never_replaces_the_character fails ("it has not come yet": the model manages to load during film), and then avatars.test_another_file_while_loading ("no lost nodes: got 3.0"). Separately both suites pass. The check "still loading" depends on the speed of the computer.
