# Scenes

A scene is a tree of objects. It is stored in the project separately from the graph, and the "Scene" node shows it. There can be several scenes: the list
and the "+" button are at the top left. You can also edit a scene that is not on the air.

| Object | What it is |
|---|---|
| Model | a built-in one ("Santa Hat", "Santa Beard", "Christmas Tree") or your own `.glb` / `.gltf` file ("Import file..."); a clip from the file plays in a loop, once when shown or only by an event ("Play"), "Speed" sets how fast |
| "Avatar" | a 3D character from a `.vrm` file, repeats your head, facial expressions and hands, see [3D avatar](avatars.md#3d-avatar) |
| "Light" | a light: directional, point or spot |
| "Camera" | a camera of the scene, not related to the real webcam; one is active, the tree marks it with "Shown" |
| "Webcam" | you, cut out of the video: a plane in the space of the scene |
| "Head" | your head inside "Webcam" or the head of the character inside "Avatar"; everything inside it moves with it. In "Webcam" it disappears when the face is not visible, in "Avatar" it stays |
| "Hand" | your palm inside "Webcam", left or right ("Side"); everything inside it moves and turns with the hand and disappears when the hand is not visible, see [Hands](tracking.md#hands). Inside "Avatar" it is the palm of the character |
| "Particles" | falling copies of a picture: snow, or confetti, leaves or hearts with your own picture. "Area" is the size of the region, a negative speed makes them rise |
| "Timer" | shows nothing: sends a signal to scripts by time, see [Timers and connected objects](scripts.md#timers-and-connected-objects) |
| "Sound" | shows nothing: plays a WAV, OGG or MP3 file while the scene is on the air, see [Sounds](#sounds) |
| Image, "Text" | your own picture ("Import file...") and text over the frame |

- **What covers what** depends on depth: an object farther than "You" is behind you, one closer to the camera is in front of you.
- **A nested object** moves, turns, scales and hides together with its parent. Drag a row in the tree to change the parent.
- **Units:** 3D objects use centimeters to the right, up and toward the viewer; images and texts use percent of the frame height from its center.
  In a mirrored preview, "right" is left.
- **The background** ("Scene settings" → "Background") is the video that came to the node or a color: they fill the frame behind all objects with any camera.
  "Transparent" means no background, the scene is put over another video with the "Blend" node.
- **Another camera** is chosen with the "Show this camera" button, an event or a script. "Scene settings" → "Camera move time, s" is how many seconds the picture takes to move
  to the new camera, 0 switches at once. On the "Scene" tab the camera always switches at once, the move is visible on the air.
- **Your own files** are copied into the project folder, see [Files](projects.md#files).

**Two views at once.** Add a second "Scene" node, choose the same scene in it and connect the same video and mask as for the first one. Choose a
camera in the "Camera" field: such a node does not react when the active camera changes. To put the view in a corner, pass it through "Transform" and connect it to overlay of "Blend".
"Images and texts" removes the titles so that they are not repeated, "Background" → "Transparent" removes the background, and "Resolution" set to "Half" or "Quarter" saves the graphics card some work.

The "3D" and "2D" views show a copy of the scene where you move with the camera. While you drag an object, the picture stands still.
To fit a hat calmly, turn off "Live camera": a still frame remains, and "Refresh frame" takes a new one.
While there is no camera, a drawn figure stands in for you. The grid, arrows and outlines do not go on the air, and looking around in the editor does not change
the camera on the air. Images and text are placed in the "2D" view.

Limitations:

- You are flat in the scene: it shows if the scene camera moves far to the side.
- The video in the background includes you too. If you move "You" or the camera, a second copy appears behind. In that case choose a color as the background.
- The background does not come closer or shift with the scene camera.
- Light changes only the models, the colors of the video stay the same.
- The mask cuts off thin strands of hair, and on a slow computer it lags behind fast movements. Place objects behind you so that your outline
  crosses them as little as possible: beside the shoulder, not right behind the head.

## Sounds

A "Sound" object gives a scene its own music or noise: a calm track for a break, the crackle of a fireplace. Choose "Add object" → "Sound",
or drop a sound file on the scene.

- **It is heard** through the "Sounds" node: add it on the "Pipeline" tab, link it to "Voice output", and turn on the virtual microphone or "Monitor",
  see [Voice](voice.md). The graph decides what happens to the sound next; the scene decides what plays and when.
- **"Play when the scene is shown"** starts it together with the scene. Without it the sound waits for an [event](events.md) or a [script](scripts.md#sounds).
- **"Loop"** repeats it. "Volume" is in decibels.
- **"Fade in"** and **"Fade out"** are how many seconds it takes to come and go. When the scene leaves the air, its sounds fade out and end.
  When it comes back, they start from the beginning.

A sound has no place in the scene: it is equally loud wherever the camera is.

## Motion and appearing

Models, particles, images and texts have the "Motion" and "Appear" fields in the inspector.

- **"Motion"** is a built-in motion: "Sway", "Bob" (up and down), "Spin" and "Pulse".
  "Motion strength" is the strength, "Motion period" is the period in seconds. Nested objects move with their parent, the saved place does not change.
- **"Appear"** is how the object appears and disappears: "At once", "Fade", "Pop", "Drop"; "Appear time" is how many seconds it takes.

In the editor everything stands still, so that it is easy to place objects. The "Play" button above the view plays the animations only in the editor, not on the air.
