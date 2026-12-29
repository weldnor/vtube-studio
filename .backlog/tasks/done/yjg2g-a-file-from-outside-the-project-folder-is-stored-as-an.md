---
id: yjg2g
title: 'A file from outside the project folder is stored as an absolute path, and the project cannot be moved'
priority: medium
tags:
  - bug
links: []
metadata:
  schema: 2
  created: 2026-12-26T00:18:34Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/graph/project_model.gd
      - apps/vtube-studio/godot/scene_editor/scene_edit.gd
      - apps/vtube-studio/godot/editor/param_control.gd
    branch: main
    commit: 65f4fc67efaed99ef0ad202b6a16041d712ffb06
  refs:
    - change:add-project-assets
---
ProjectModel.to_project_path removes only the prefix of the project folder; a model, an avatar or a picture chosen in the dialog from another place (for example, Downloads) stays in .vtube as an absolute path. The file is not copied, there is no warning. After the folder is moved to another computer or the original is deleted, the asset is not found, although the requirement "Asset paths" (specs/projects) promises portability. Idea: copy the chosen file into assets/ next to the project (for .gltf, together with its external .bin files and textures) or offer to do it.
