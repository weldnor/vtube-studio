---
id: kjj4z
title: 'Tracker tests fail in CI on a temporary download failure: fetch_path does not retry, and the python job has no cache'
priority: medium
tags: []
links: []
metadata:
  schema: 2
  created: 2026-12-24T21:18:30Z
  author: agent
  source:
    files:
      - apps/vtube-studio/python/packages/vtube-tracker/src/vtube_tracker/models.py
      - .github/workflows/ci.yml
    branch: add-node-frames
    commit: 92523cd2603ad3b2dfac33b4650bde52bcc989c6
  refs:
    - ci:51668358545
---
CI run 51668358545 (python windows-latest, PR #5) failed: GitHub answered 503 Backend.max_conn reached for head-pose-face-detection-female.mp4, and several tracker tests ended with ModelError. fetch_path in models.py makes one attempt, and actions/cache in ci.yml exists only for Godot, so the files are downloaded in every run. As a result CI goes red at random. Suggestion: retry the download on temporary errors and cache the models folder in the python job.
