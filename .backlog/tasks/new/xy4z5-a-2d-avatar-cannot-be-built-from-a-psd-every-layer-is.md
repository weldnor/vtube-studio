---
id: xy4z5
title: 'A 2D avatar cannot be built from a PSD: every layer is exported and placed by hand'
priority: low
tags:
  - idea
links: []
metadata:
  schema: 2
  created: 2026-12-25T23:52:20Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/common/assets.gd
      - apps/vtube-studio/godot/templates/avatar-2d.vtube
      - README.md
    branch: main
    commit: 6454c9f9a164b52053a4649c71cc5483653e2bad
  refs: []
---
Characters are usually drawn in layers in a PSD, but the application opens only PNG, JPEG and WebP (Assets.IMAGE_EXTENSIONS). So for a 2D avatar of your own you have to export every layer as a separate file, replace the pictures in the "2D avatar" template one by one and adjust position and size by hand, see the "2D avatar" section in the README.

Idea: create "Image" objects from a .psd file, keeping the order, position and visibility of the layers, and save the layers into the project folder as PNG. From the names of the layers (head, eyes open and closed, mouth open and closed) links to tracking channels can be suggested, as in the template.

To think through: groups of layers, masks and blend modes, which "Image" does not have; importing a changed PSD again without losing links; the center of rotation (a picture turns around its middle, so cropping a layer to its content will move the neck); what to read PSD with. The import does not give deformations as in Live2D (nnvsn) and Inochi2D (f12r7).
