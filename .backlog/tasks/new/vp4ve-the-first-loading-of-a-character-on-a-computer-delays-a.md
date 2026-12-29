---
id: vp4ve
title: The first loading of a character on a computer delays a frame by 100 ms or more
priority: medium
tags:
  - bug
links: []
metadata:
  schema: 2
  created: 2026-12-28T23:52:40Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/scene/avatar/avatar_loader.gd
    branch: template-pictures
    commit: 676c2f2c0b01051369f5a77326546270bfbfef42
  refs:
    - change:add-project-assets
---
While the shaders of the character are not in the cache, one frame is delayed when it loads, although AvatarLoader warms up the materials. With an empty application cache: 100 ms for simple.vrm of 10 KB, 128 ms for godette.vrm, 145–157 ms for a character of 193 MB; once, in the very first run with new materials, 1049 ms. With a ready cache the worst frame is 24–29 ms. The size of the file does not matter. In a call the video freezes for a moment. To check: which shader or pipeline is prepared in the main thread, and whether it is missing in AvatarLoader._warm_up. The measurements are in design.md of the change add-project-assets.
