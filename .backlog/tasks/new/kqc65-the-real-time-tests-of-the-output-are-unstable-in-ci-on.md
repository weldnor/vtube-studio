---
id: kqc65
title: 'The real-time tests of the output are unstable in CI on macOS: the timer accuracy check does not always skip them'
priority: medium
tags: []
links: []
metadata:
  schema: 2
  created: 2026-12-24T20:32:12Z
  author: agent
  source:
    files:
      - apps/vtube-studio/python/conftest.py
      - apps/vtube-studio/python/packages/vtube-output/tests/test_output.py
    branch: fix-silent-failures
    commit: 7417fae35124b825c8e3de8d6aba9095a9434ca8
  refs: []
---
The CI runs on main after merging PR #1 and #2 (51636975600, 51642712999) failed on macos-latest: test_frames_are_not_lost_at_the_same_rate (41-44 frames of 75) and test_faster_source_does_not_speed_up_the_output. In the logs of ci.sh, sleep(1 ms) was 6 ms late with a threshold of 5 ms, but the tests were not skipped: the oversleep fixture measures the timer once per session, and the accuracy on the runner changes. The same tests passed on the PRs, so main goes red at random. Suggestion: measure the timer right before every such test and once more after a failure.
