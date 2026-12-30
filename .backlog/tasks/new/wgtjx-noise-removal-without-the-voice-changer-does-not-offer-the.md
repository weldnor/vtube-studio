---
id: wgtjx
title: Noise removal without the voice changer does not offer the video delay
priority: medium
tags: []
links: []
metadata:
  schema: 2
  created: 2026-12-30T13:28:45Z
  author: agent
  source:
    files:
      - apps/vtube-studio/godot/editor/denoise_panel.gd
      - apps/vtube-studio/godot/editor/sound_nodes.gd
    branch: main
    commit: 64cfe5236763d1db118a371b498b6885843bc087
  refs: []
---
'Set video delay' is only on the 'Voice changer' node. With 'Noise removal' alone the voice may be later than the picture too: in a run with a video file instead of a camera the sound took 211 ms and the picture 32 ms, so Session.advised_video_delay gave 170 ms and nobody showed it. Without any node it was 60 ms there. With a real camera the picture is later, so it has to be looked at with one. The advice could move from VoicePanel to ProcessPanel, or to the list of outputs.
