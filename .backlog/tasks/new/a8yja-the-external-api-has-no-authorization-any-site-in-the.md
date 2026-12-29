---
id: a8yja
title: 'The external API has no authorization: any site in the browser can control it'
priority: high
tags:
  - security
links: []
metadata:
  schema: 2
  created: 2026-12-24T21:57:30Z
  author: agent
  source:
    branch: add-node-frames
    commit: 92523cd2603ad3b2dfac33b4650bde52bcc989c6
  refs:
    - change:add-external-api
---
The change add-external-api puts security off on purpose: when started with --api there is no token, and a site in the browser can open a WebSocket to 127.0.0.1. Tokens that can be revoked are needed, and a way to pass the token to vtube call other than arguments.
