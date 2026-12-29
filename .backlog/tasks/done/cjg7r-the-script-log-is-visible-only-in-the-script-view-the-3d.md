---
id: cjg7r
title: 'The script log is visible only in the "Script" view: the "3D" and "2D" views do not have it'
priority: low
tags:
  - ui
links: []
metadata:
  schema: 2
  created: 2026-12-28T23:14:04Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/scene_editor/script_view.gd
    branch: template-pictures
    commit: 676c2f2c0b01051369f5a77326546270bfbfef42
  refs:
    - change:add-assets-panel
---
The list of script entries and errors (log_list) is inside ScriptView and is hidden while the "3D" or "2D" view is open. A user who sets up a scene does not see the text of an error until they switch to "Script". After add-assets-panel there will be a bottom panel with tabs under the scene (BottomPanel): move the log there as a "Log" tab, with a jump to the line of code on a click and a mark of a new error on the collapsed tab.
