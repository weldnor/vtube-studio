---
id: whyyy
title: The single-file build is not signed for macOS and Windows
priority: low
tags:
  - packaging
links: []
metadata:
  schema: 2
  created: 2026-12-28T20:49:02Z
  author: agent
  source:
    files:
      - apps/vtube-studio/scripts/build_binary.sh
    branch: main
    commit: 93553e942a244659b3891482d30779171398b5cf
  refs:
    - change:add-single-binary
---
The file from scripts/build_binary.sh is not signed or notarized: macOS blocks it at the first start ("Open" or xattr is needed), Windows SmartScreen shows a warning. Developer ID and Windows signing certificates and steps in release.yml are needed.
