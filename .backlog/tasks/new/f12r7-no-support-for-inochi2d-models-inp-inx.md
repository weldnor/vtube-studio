---
id: f12r7
title: 'No support for Inochi2D models (.inp, .inx)'
priority: low
tags:
  - idea
links:
  - type: related
    id: nnvsn
metadata:
  schema: 2
  created: 2026-12-25T23:01:05Z
  author: agent
  source:
    files:
      - openspec/changes/add-3d-avatars/proposal.md
    branch: main
    commit: 6454c9f9a164b52053a4649c71cc5483653e2bad
  refs:
    - https://github.com/Inochi2D/inox2d
    - https://github.com/Inochi2D/inochi2d
---
A ready-made 2D model in the open Inochi2D format (BSD-2-Clause, no agreement needed, unlike Live2D) cannot be opened. Tried on 2026-12-26 on Windows, Godot 4.7.2, outside the repository.

The official inochi2d library (main, 08aa172) does not fit: the binding for Godot does not draw (an empty loop in drawToGodot), the branch does not build, loading of parameter bindings is commented out (tryDeserializeBinding), so the models do not move.

The Rust port inox2d (d4dd9dd) works through an extension of our own on godot-rust 0.5 and a RenderingDevice renderer with stencil masks into a transparent Texture2DRD. Private fields of Puppet had to be opened to get the list of parameters. The model Aka is drawn correctly, the turn of the head, the mouth, the arms and blinking work; 0.6-0.8 ms of processor time per frame, GPU time was not measured.

The main obstacle: inox2d has no MeshGroup and no animations. The model Midori (8 MeshGroups) loses some of its deformations, and when it blinks the eyes stay over the eyelids; the probable cause is that parts inside a MeshGroup do not get into their Composite. The 0.9 format, macOS and Linux were not checked.

What will be left: a Rust build for three systems, a scene object, links between tracking channels and parameters (the author of the model names them), the interface, tests. Come back when inox2d gets MeshGroup or parameters work again in inochi2d.
