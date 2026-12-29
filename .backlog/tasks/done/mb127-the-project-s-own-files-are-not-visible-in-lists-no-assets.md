---
id: mb127
title: 'The project''s own files are not visible in lists: no assets panel and no dragging of files into the window'
priority: low
tags:
  - idea
links: []
metadata:
  schema: 2
  created: 2026-12-26T00:18:34Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/editor/model_library.gd
      - apps/vtube-studio/godot/scene_editor/scene_tree_panel.gd
      - apps/vtube-studio/godot/editor/param_control.gd
    branch: main
    commit: 65f4fc67efaed99ef0ad202b6a16041d712ffb06
  refs:
    - change:add-project-assets
    - change:add-assets-panel
---
ModelLibrary lists only the built-in models, avatars and images. Your own file has to be found through the system dialog every time, even if it is already in the project folder; a file cannot be dragged into the window from the file manager. The scenario "A model of your own" (specs/scene-3d: a file from the assets folder appears in the list of objects) is not met. Idea: show the contents of assets/ in the "Add object" menu and in the parameter lists, accept dragged files, and then, if that is not enough, make a compact "Assets" panel with thumbnails on the "Scene" tab, not a full file manager.
