---
id: cm1hm
title: 'Head object: the edges and fading of the model are lighter than they should be'
priority: low
tags: []
links: []
metadata:
  schema: 2
  created: 2026-12-24T19:53:48Z
  author: agent
  source:
    files:
      - godot/shaders/overlay.gdshader
    branch: editor-redesign-snow
    commit: 85fb2aa662b1d83841a7f814689e284bede0b021
  refs:
    - change:add-blend-node
---
The 3D pass is drawn on a transparent background: the color is multiplied by alpha in linear light and then converted to sRGB, while overlay.gdshader adds it as ordinary premultiplied sRGB. So translucent pixels (smoothed edges) are lighter than a mix with the video. In scene_3d.gdshader this is fixed with the over() function, which can be moved to a shared .gdshaderinc.
