---
id: cjnxx
title: 'A new project is created as a file right in "Documents", and neighboring projects share the scripts/ folder'
priority: medium
tags:
  - idea
links: []
metadata:
  schema: 2
  created: 2026-12-26T00:49:19Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/editor/project_library.gd
      - apps/vtube-studio/godot/editor/start_screen.gd
      - apps/vtube-studio/godot/scene_editor/scene_edit.gd
    branch: main
    commit: 65f4fc67efaed99ef0ad202b6a16041d712ffb06
  refs:
    - change:add-project-assets
---
ProjectLibrary.project_path puts <name>.vtube right into the chosen folder ("Documents" by default), and scripts are created in scripts/ next to the file. Two projects in one folder mix their scripts, and with the future assets/ (mb127, yjg2g) they will mix assets too: a project cannot be moved by copying one folder. Idea: create <name>/<name>.vtube, assets/ and scripts/ appear when needed; the graph and the scenes stay in one file, old projects open as they are. To give a project to another person, export to .zip.
