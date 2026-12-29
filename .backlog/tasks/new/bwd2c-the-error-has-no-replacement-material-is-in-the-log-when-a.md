---
id: bwd2c
title: The error "has no replacement material" is in the log when a VRM model is loaded
priority: low
tags: []
links: []
metadata:
  schema: 2
  created: 2026-12-28T22:39:41Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/addons/vrm/1.0/VRMC_materials_mtoon.gd
      - apps/vtube-studio/godot/scene/avatar/avatar_loader.gd
    branch: main
    commit: a0212235a765b065c787b64efc23179cf7c80a43
  refs: []
---
When a 3D avatar is loaded (commit a021223, Windows, Godot 4.7.2), the vrm addon writes push_error from _import_post: "Mesh 0 material 0 name Face has no replacement material", and the same for Mesh 1 / Body. The material of the surface is not found in spatial_to_shader_mat, so it is not replaced with MToon. The application keeps working; how this affects the look of the model and which model was open has not been checked.
