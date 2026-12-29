---
id: jps3q
title: Projects with a 2D and 3D avatar are shown with the picture of the New Year template in Recent projects
priority: low
tags: []
links: []
metadata:
  schema: 2
  created: 2026-12-28T22:57:34Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/editor/project_library.gd
    branch: main
    commit: a0212235a765b065c787b64efc23179cf7c80a43
  refs: []
---
ProjectLibrary.summary chooses the picture by the types of nodes: any project with SceneRender whose scene has something besides a camera, a person, a head and hands gets the new-year picture. So projects from the 2D avatar and 3D avatar templates are shown with a hat and a Christmas tree, and the avatar-2d and avatar-3d pictures never appear in the list. The content of the scene has to be told apart (an avatar object, pictures with links), or the name of the template has to be stored in the project.
