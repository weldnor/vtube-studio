---
id: df47k
title: 'No shared asset library: your own character or prop is imported into every project again'
priority: low
tags:
  - idea
links: []
metadata:
  schema: 2
  created: 2026-12-28T23:09:18Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/editor/model_library.gd
    branch: template-pictures
    commit: 676c2f2c0b01051369f5a77326546270bfbfef42
  refs:
    - change:add-project-assets
    - change:add-assets-panel
---
After add-project-assets your own files are visible only in their project (assets/). A character, a logo or a prop needed in several projects will have to be found on the disk every time. Idea: an ordinary folder on the computer (its path is in the application settings), whose files are the "My library" group between "Project" and "Built-in" in the lists and the "Assets" panel; the action "Add to library" for a file of the project. When used, a file is copied into assets/ of the project, .vtube has no references to the library, so moving and exporting do not break. Updating a file in the library does not change projects by itself. Out of scope: cloud, tags, version synchronization. Take it up after add-project-assets and add-assets-panel, if repeated imports really get in the way.
