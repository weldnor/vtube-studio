---
id: cjnbd
title: 'The "Add" menu on the "Scene" tab covers its own button in a 720 px window, and a slow click adds an object at once'
priority: low
tags: []
links: []
metadata:
  schema: 2
  created: 2026-12-25T16:09:37Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/scene_editor/scene_tree_panel.gd
    branch: scene-scripts-editor-plan
    commit: b80f16b77f65ecca905d736920b639a85b593886
  refs: []
---
In a 1280×720 window the add menu (514 px, y 206–720) does not fit above the button (y 678–708) and lies over it. If the mouse button is not released at once, the release hits the item under the cursor: in the scene_editor test a click on "Add" added "Text". The list grows with every built-in object. A possible solution is submenus by group or opening the menu to the side of the button.
