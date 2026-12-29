---
id: gd1kw
title: 'A failure of the analysis (mask, pose) is not shown to the user, and the analysis never starts again'
priority: high
tags: []
links: []
metadata:
  schema: 2
  created: 2026-12-24T18:52:14Z
  author: agent
  source:
    files:
      - python/packages/vtube-tracker/src/vtube_tracker/analysis.py
      - python/packages/vtube-tracker/src/vtube_tracker/tracker.py
      - godot/graph/session.gd
    branch: main
    commit: b812418f1a924b7be4b9da8c036494118d45e195
  refs:
    - commit:2189a7a
    - change:fix-silent-failures
---
If MaskAnalyzer or PoseAnalyzer could not be created (for example, the model was not downloaded without a network) or failed while working, the AnalysisWorker thread ends but stays in Tracker._workers, so _set_analyses does not restart it until the set of analyses changes. An error of start before the camera opens is erased at once: _capture sends ack, and Session._on_tracker_control clears tracker_error on ack. Reproduced with a fake analyzer that fails on creation: error comes, then ack; after a new configure the analyzer is not created again. Consequences: without the model the whole frame is blurred with no explanation; if the mask failed while working, Godot keeps applying the last one, and the place where the person was stays sharp, so the background may become visible.
