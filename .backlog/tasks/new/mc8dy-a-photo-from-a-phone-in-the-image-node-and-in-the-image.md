---
id: mc8dy
title: A photo from a phone in the "Image" node and in the "Image" object may lie on its side
priority: medium
tags:
  - bug
links: []
metadata:
  schema: 2
  created: 2026-12-24T23:59:30Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/common/assets.gd
    branch: add-scene-editor
    commit: 035e963564c4951b65e5369f0494115e0bec123c
  refs:
    - change:add-blend-node
---
Godot 4.7.2 ignores the EXIF rotation: Image.load_from_file returns a 40x20 JPEG with Orientation=6 as 40x20, while image viewers show 20x40. Pictures are read by Assets._read_image, so this concerns the "Image" node and the "Image" and "Particles" scene objects. Solution: read the Orientation tag and call rotate_90/flip after loading. For now the README advises saving the photo again.
