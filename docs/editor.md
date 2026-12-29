# Node editor

The tabs at the top: "Pipeline" is the graph, that is, how the video is processed; "Scene" has objects, lights and cameras;
"Events" is what happens on a key, a smile or a timer. You can switch between them during a call too.

The "Pipeline" tab has the graph on the left, and the preview, the list of outputs and a line with latency and FPS on the right ("Show stages" shows the time of each stage).
The final picture is the one that comes to the "Output" node: the preview shows it and the virtual camera gets it.
The preview always works, but the picture goes to the virtual camera only when it is turned on:
with the switch in the "Outputs" list or the "Start all" button. If the camera did not open, setup steps
and the "Check again" button appear there.

Drag across a number on a node to change it; click the number itself to type a value.

Drag a link with the mouse from an output (on the right of a node) to an input (on the left). Sockets of the same color can be connected,
and a new link to an occupied input replaces the old one. Errors are shown on the nodes themselves, and until they are fixed
the picture stays the last good one.

Links are deleted as in Blender:

- **Knife:** hold `Ctrl` and draw across the links with the right mouse button. The links that you cross are deleted in one undo step.
  `Esc` before releasing the button cancels the cut.
- **From the input:** pull the link off the input and drop it on an empty place.
- **Delete a node with reconnection** (`Ctrl+X`): the node is deleted, and what came into it is connected to where it went.
  The bypass uses the same socket that passes through a muted node (`video` or `mask`); links that do not fit by type simply disappear.
- **Take a node out of the chain** (`Alt+D`): the same, but the node stays where it is, without links.

A node can be inserted into a link, also as in Blender: drag a node without links onto a link. A suitable link is highlighted,
and the node goes into it when you release the button. The source of the link goes to the input of the node, and the output of the node goes where the link went; if the node
covers the next one, that one moves to the right. The sockets must fit by type, otherwise the node is just moved.
While `Alt` is held, the node is not inserted.

## Example: background blur, a hat, a Christmas tree, a lamp and two cameras from scratch

1. Create a project from the "Camera only" template: its camera is connected to "Output".
2. On the "Camera" node, choose a camera in the "Device" list.
3. Press `Shift+A` and add "Person mask", then "Background blur" and "Scene" in the same way. A new scene appears in the project together with the "Scene" node.
4. Connect the outputs to the inputs:

   | Output | Input |
   |---|---|
   | "Camera" → video | "Person mask" → video |
   | "Camera" → video | "Background blur" → video |
   | "Person mask" → mask | "Background blur" → mask |
   | "Background blur" → video | "Scene" → video |
   | "Person mask" → mask | "Scene" → mask |
   | "Scene" → video | "Output" → video |

   While some inputs of the new nodes are not connected, they show an error; this is normal.
   Only errors on the way to "Output" stop the picture.
5. On the "Background blur" node, set "Radius" (the strength of the blur).
6. Press "Edit" on the "Scene" node: the "Scene" tab opens. A new scene already has a camera, "You" (you, cut out of the video) and "Head".
7. Press "Add object" → "Santa Hat": the hat sits on your head. Add "Christmas Tree" in the same way: the tree stands behind you on the right.
   Move it with the arrows or type numbers into "Position".
8. Add a "Light": this is the lamp. Bring it to the tree, choose a warm "Color" and increase "Energy".
9. Add a "Camera": the second camera appears at the same place as the first one. Name it "Close-up", move it closer and press
   "Show this camera": the live picture switches to it. The same button of the first camera takes you back.
10. Save the project (`Ctrl+S`), press "Start all" and choose the virtual camera in Zoom.

## Background replacement and overlays

The easiest start is the "Virtual background" template: you over a picture. Choose your own picture in the "Image" node → "Import file...".

- **"Image"** is a PNG, JPEG or WebP picture as video. "Fit": "Cover" fills the frame and crops the rest, "Contain" shows the whole picture
  and leaves the margins transparent. It does not need a camera: "Image" → "Output" is a ready-made standby image.
- **"Blend"** puts the video of the overlay input over the video of the video input. "Opacity" is the strength, "Mode" is "Normal", "Add", "Multiply"
  or "Screen". If a "Person mask" is connected to mask, only the person stays on top; "Feather" is the softness of the edge.
  While there is no fresh mask, only the lower video is visible, and the room does not get into the frame.
- **Background replacement:** "Image" → video, "Camera" → overlay, "Person mask" → mask.
- **3D scene over a picture:** choose the "Transparent" background in the scene and connect "Scene" to overlay. With the "Video" background the scene covers the whole picture.
- **"Transform"** moves, scales, rotates and crops the video, everything around it is transparent. "Center" is where the middle of what is left
  after cropping goes, in parts of the frame; "Angle" is clockwise. Video in a corner: "Scale" 0.3, "Center" 0.83 and 0.17, then to overlay of "Blend".
- **Transparency** is respected by "Blend", "Transform" and the "Browser source" output ([transparent background for OBS](virtual-camera.md#transparent-background-for-obs)).
  The other nodes, the preview and the virtual camera show transparent places as black.
- **Be careful with "Mute" on a scene at overlay:** a muted scene lets the camera video through, and the room appears instead of the picture.
  To remove the upper layer, mute "Blend" itself.
- **A photo from a phone** may lie on its side: the rotation stored in the file (EXIF) is ignored. Save such a photo again in any editor.

## Size and FPS

"Format" above the "Outputs" list changes the size and the rate of the picture, including to a vertical one. The application opens the camera with the same size.
If outputs are on, it asks first: the virtual camera is reopened, and the call may lose it for a moment.

## Photos and videos

The "Photo and video" section under the "Outputs" list saves the same picture that the virtual camera gets. The outputs do not have to be on.

- **"Record"** (also in the header, on every tab) writes an MP4 with the size and FPS of the project, until you press "Stop". The recording time is shown on both buttons.
  "Start all" and "Stop all" do not affect the recording.
- **"Record the sound"** adds the sound of the "Voice output" node to the video, also your voice. It is off by default and is chosen before the recording, see [Voice](voice.md).
- **"Take photo"** saves a PNG. Transparent places are black in photos and videos.
- **The files** are in the `vtube-studio` folder inside the system folder for videos, "Open folder" opens it. Another folder can be set in the "Settings" window,
  "Folder for photos and videos".
- **A crash** does not spoil the video: only the last seconds are lost. If "Format" changes, the recording goes on in a new file.

## Masks

- **"Person mask" → "Quality".** "Accurate" compares two models and picks up objects behind the head less often, but it loads the processor more
  and downloads 6 MB when first turned on. "Fast" is enough for blur, "Accurate" is better for background replacement: it is already chosen in the
  "Virtual background" template. If one node uses "Accurate", all of them get the accurate mask.
- **"Shape mask"** is a rectangle, an ellipse or a gradient. "Center" and "Size" are parts of the frame, "Softness" is the softness of the edge. For example, together with
  "Person mask" in "Combine masks" ("And") it leaves only the person inside the shape. To make a gradient smooth along its whole length, raise
  "Feather" of the next node to 0.5.
- **"Transparency mask"** is a mask from the transparency of the video: for a PNG picture it selects the drawing itself.
- **"Invert mask"** swaps the person and the background. For example, "Person mask" → "Invert mask" → "Background blur" blurs you instead of the room.
- **"Combine masks"** joins two masks. "And" is where both are, "Or" is where at least one is, "Subtract" is the first without the second,
  "Xor" is where exactly one is.
- **While there is no fresh mask of the person,** "Invert mask" and "Combine masks" give an empty mask, and "Background blur" blurs the whole frame, even if the mask is inverted.

## Color

- **"Color"** is a source: a solid color, "Linear gradient" (with "Angle") or "Radial gradient" ("Center" and "Radius").
  It can serve as a plain background in "Blend" instead of a picture.
- **"Color correction"** has exposure, contrast, saturation, gamma, "Hue", temperature and "Tint".
  With a mask at the mask input, only the selected part changes: "Person mask" → "Invert mask" → mask darkens the background and leaves the face alone.
- **"LUT"** is a color table from a `.cube` file, with "Strength" and an optional mask.
- **"Color key"** is a chroma key: a mask by color. By default ("Invert" is on) it selects everything except the key color, that is, the person
  in front of a green screen. Shadows on the cloth count as background too. The mask can be joined with "Person mask" in "Combine masks".
- **Eyedropper:** press "Pick" next to a color, then click the preview or a picture on a node. It takes the average color of 5×5 pixels,
  is undone like any edit, and `Esc` leaves without changes.

## Mirror

The "Output" node has two mirrors. "Mirror preview" flips only the preview: people are used to seeing themselves as in a mirror.
"Mirror output" flips what goes to the virtual camera; it is usually off, so that text in the frame can be read.

## Preview in the middle of the graph

"Video preview" and "Mask preview" show the picture right on the node and pass it on unchanged. Put them between nodes or
at the end of a separate branch, as many as you like. White in a mask is what is selected. "Mirror" flips only what is shown.
"Person mask" still connects directly to "Camera", not through a preview.

The "Background blur" template has all of this: an inverted mask darkens the blurred background.

## Frames

A frame with a name and a color groups nodes in the graph, as in Blender. It does not affect the picture.

- **Create:** select nodes and press `Ctrl+J` or the "Frame" button. The frame adjusts to the size of its content.
- **Move:** drag the frame, the nodes move with it.
- **Add a node:** drag it onto the frame. **Remove:** select the node and press `Alt+P`.
- **Name and color:** the "Frame" panel on the right, when one frame is selected. `F2` and a double click on the frame lead to the name.
- **Delete:** `X` on a frame removes only the frame, the nodes stay. An empty frame disappears by itself.

## Log

The "Log" tab at the bottom of the window, on every tab of the editor, keeps what has happened since the start: errors of the camera, the outputs and
the sound, events, and what scripts print. A click on an entry opens the node, the event or the line of the script that it is about.

- "Problems" shows errors and warnings, "Errors" only errors. The list next to them chooses one source, for example "Script".
- The same message is written once with a counter, `×24`.
- A new error adds a number to the title of the closed tab. The panel never opens by itself, so nothing moves during a call.
- "Copy" takes the entries that are shown, for a bug report. Look through them first: they may have names of files and folders.

The red card on the right is about what is wrong now, the log keeps it after it has ended. The log is not saved to a file.
