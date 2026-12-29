# Face and hand tracking

## Objects follow the face

A field of an object can be linked to a movement of the head or to a facial expression: a picture tilts with the head, a mouth opens when you talk.

1. Select an object on the "Scene" tab. Fields that can be linked have a button with chain links on the right.
2. Press it and choose a channel, for example "Head tilt". Every axis of a model's position and rotation is linked separately.
3. For a number, set "Channel" (which movement counts) and "Adds" (how much to add to the saved value). To make the object
   move the other way, swap the numbers in "Adds". For "Visible" there is "On when": "above" or "below", and a threshold.

The bar under the settings shows the channel now, the mark on it is the threshold. Colored chain links mean that the field is linked; "Not linked" removes the link.
You can still move the object with the mouse: the saved place changes, and the movement of the face is added to it.
Links do not work on a still frame, turn on "Live camera". Events and scripts are stronger than links.

| Channels | Values |
|---|---|
| "Head turn", "Head nod", "Head tilt" | degrees; plus is right in the frame, up, clockwise |
| "Head left and right", "Head up and down" | shift of the head in percent of the frame height |
| "Head near" | 0 is the usual distance, 1 is twice as close |
| "Mouth open", "Smile", "Raised eyebrows", "Blink", "Left eye closed", "Right eye closed" | from 0 to 1; left and right are yours |
| "Look left and right", "Look up and down" | where the eyes look, from −1 to 1 |
| "Face is visible" | 1 while the face is visible |
| "Mouth by camera or voice", "Loudness of the voice", "Voice says A", "… I", "… U", "… E", "… O" | the voice from the microphone, from 0 to 1, see [Mouth driven by voice](avatars.md#mouth-driven-by-voice) |
| "Left hand: …", "Right hand: …" | hand channels, see [Hands](#hands) |
| "Detailed" | 51 separate movements of the face, from 0 to 1 |

When the face has not been visible for half a second, all its channels smoothly return to rest. Each hand does the same, separately from the face and the other hand.

**Calibration.** If the camera stands to the side, or the application takes your calm face for a smile, open the "Tracking" panel on the right of the "Scene" tab,
look at the monitor with a calm face and press "Set neutral pose". "Reset" forgets this pose. It is remembered on this computer for each camera
and does not go into the project. A hat stays on the real head. Calibrate before you set the thresholds of events: a smile and other expressions are measured from the calm face.

## Hands

The application sees up to two hands. Left and right are yours. The hand model (8 MB) is downloaded at first use and works only when hands are needed by
the scene on the air (for example, it has an "Avatar"), an event, a script or the open "Hands" group of the "Tracking" panel.

**An object in the hand:**

1. On the "Scene" tab, press "Add object" → "Hand". The object appears inside the selected "Webcam" or "Avatar", or inside the first of them if none is selected. Choose the hand in the "Side" field.
2. Add a model and drag it onto "Hand" in the tree.
3. Set its "Position" near zero: this is the center of the palm. Up is toward the fingers, forward is out of the palm.

Inside "Webcam", the object changes its size with the distance to the camera and disappears when the hand is not visible; "Hide after the hand is lost" sets after how many seconds.
Inside "Avatar", the object lies on the palm of the character and is always visible: a lowered hand holds it just like a raised one.

**Channels.** A field can be linked to a hand in the same way as to the face. Each hand has its own channels:

| Channels | Values |
|---|---|
| "is visible" | 1 while the hand is visible |
| "left and right", "up and down" | the center of the palm in percent of the frame height from its center; plus is right in the frame and up |
| "tilt" | degrees: 0 is fingers up, plus is clockwise |
| "near" | 0 is 60 cm from the camera, 1 is twice as close |
| "fist", "pinch" | a fist and a pinch, smoothly from 0 to 1 |
| "thumb", "index finger", "middle finger", "ring finger", "pinky" | how bent the finger is: 0 is straight, 1 is bent |
| "open palm", "pointing up", "victory", "thumb up", "thumb down" | how surely the gesture is recognized, from 0 to 1 |

The "Hands" group in the "Tracking" panel shows live values. "Set neutral pose" does not affect hands.

**Limitations.** Good light is needed: in the dark, a fast-moving hand is blurred and gets lost. Hands near the face, crossed hands and hands turned edge-on are the hardest to see.
The object is always drawn over the fingers, so it does not look gripped by them.
On a slow computer the hand model loads the processor noticeably.
