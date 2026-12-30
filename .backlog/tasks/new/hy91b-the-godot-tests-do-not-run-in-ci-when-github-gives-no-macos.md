---
id: hy91b
title: The Godot tests do not run in CI when GitHub gives no macOS runner
priority: high
tags:
  - ci
links: []
metadata:
  schema: 2
  created: 2026-12-29T18:08:12Z
  author: agent
  source:
    files:
      - .github/workflows/ci.yml
    branch: claude/project-thread-httwm9
    commit: 64cfe5236763d1db118a371b498b6885843bc087
  refs: []
---
The godot job needs all native jobs, native (macos-latest) included. When no macOS runner is acquired within 15 minutes, that job is cancelled and godot is skipped, so no Godot test and no export runs at all. Seen on main in CI runs 52553496937 and 52574843821, and on PRs in 52567657946 and 52571811756 (2026-12-29). Suggestion: run the tests after the Linux library only, and check the export with all three libraries in a separate job.
