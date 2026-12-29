---
id: rc5kk
title: The segmentation model is downloaded from the latest address with a fixed checksum
priority: medium
tags: []
links: []
metadata:
  schema: 2
  created: 2026-12-24T18:52:14Z
  author: agent
  source:
    files:
      - python/packages/vtube-tracker/src/vtube_tracker/models.py
    branch: main
    commit: b812418f1a924b7be4b9da8c036494118d45e195
  refs:
    - commit:2189a7a
    - change:fix-silent-failures
---
SEGMENTER in models.py points to .../float16/latest/..., while SHA-256 is fixed. When Google updates latest, the download will fail with 'unexpected checksum' for all new users. The address .../float16/1/... now has a file with the same checksum (checked on 2026-12-24), so it is enough to replace latest with 1, as in FACE_LANDMARKER.
