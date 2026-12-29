---
id: q4fd5
title: openspec validate --all --strict fails on the node-editor specification
priority: low
reason: OpenSpec was removed from the repository
tags:
  - openspec
links: []
metadata:
  schema: 2
  created: 2026-12-28T20:49:02Z
  author: agent
  source:
    files:
      - openspec/specs/node-editor/spec.md
    branch: main
    commit: 93553e942a244659b3891482d30779171398b5cf
  refs: []
---
Requirement 12 in openspec/specs/node-editor/spec.md is longer than 500 characters; in strict mode a warning counts as an error, and the check of the whole OpenSpec already fails on main.
