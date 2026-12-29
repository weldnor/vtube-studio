---
id: hkk4b
title: 'test_recording_over_the_protocol fails now and then: the file of the second recording is not there yet'
priority: low
tags:
  - tests
links: []
metadata:
  schema: 2
  created: 2026-12-29T18:08:12Z
  author: agent
  source:
    files:
      - apps/vtube-studio/python/packages/vtube-output/tests/test_recording.py
    branch: claude/project-thread-httwm9
    commit: 64cfe5236763d1db118a371b498b6885843bc087
  refs: []
---
CI run 52574843821 (python ubuntu-24.04, 2026-12-29): 'assert Path(second).exists()' failed after the reply to close; the test passed in run 52571811756 and locally. Whether the test or the recording is at fault has not been checked.
