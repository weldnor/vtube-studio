# Avatars

## 2D avatar

The "2D avatar" template shows a drawn character instead of you. The camera video is needed only for the movements and does not get into the frame.
To use your own character:

1. Draw the layers as PNG files with a transparent background: body, head, hair, open and closed eyes, open and closed mouth.
   A picture turns around its middle, so leave enough empty space under the head for the middle to be at the neck.
   Draw the hair on a canvas of the same size as the head.
2. Create a project from the template, select "Head" on the "Scene" tab and choose your file in the "Image" field. Replace the other layers in the same way.
3. Move the layers and adjust "Height". The links are kept.
4. Turn on "Live camera", talk and blink. If the mouth opens too early or too late, change the threshold of "Visible" in **both** layers of the mouth,
   so that exactly one is always visible. Do the same with the eyes.

## 3D avatar

The "3D avatar" template shows a 3D character instead of you. It turns its head, blinks, talks, smiles and moves its arms with you, there are no links to set up.
The camera video does not get into the frame. When the face is not visible, the character stays in the frame, breathes and blinks by itself.

**Your own character.** You need a `.vrm` file of version 0.x or 1.0. You can make one in the free program [VRoid Studio](https://vroid.com/en/studio),
ready-made ones are on [VRoid Hub](https://hub.vroid.com/en). Every model has its own terms of use, check them.

1. On the "Scene" tab, select "Avatar" and press "Import file..." in the "Avatar" field. The file is copied into the project folder,
   and the old character stays visible while the new one is loading.
2. The place of the object is under the feet of the character. If the face is not in the frame, change the vertical "Position".

To add a character to your own scene, use "Add object" or drag a `.vrm` file into the window. Choose a color as the background of the scene: with the "Video" background you are in the frame too, and the inspector warns about it.

- **"Expression"** is an emotion: "Happy", "Angry", "Sad", "Relaxed" or "Surprised". The model's own expressions, such as a blush or glasses, appear in the same list in the "Own expressions" group after the file is loaded.
  A script can change the expression, for example on a key: `self.expression = "happy"` or `self.expression = "Blush"`, the case does not matter. If the model has no such expression, the face stays calm and the field says "(not found)".
- **"Strength of movements"** is how strong the movements and expressions are: 1 is like yours, 2 is twice as strong.
- **"Arms follow your hands"**: the arms and fingers of the character repeat yours while your hands are visible in the frame, otherwise the arms are down. The application guesses the elbows.
  The arms may pass through clothes or hair. On a slow computer you can turn this off: the hand model will not work.
- **"Mouth"** is what the mouth follows: "Camera", "Microphone" or "Camera and microphone", see [Mouth driven by voice](#mouth-driven-by-voice).
- **"Physics"**: hair and clothes swing if the model describes it.
- **A hat on the character:** select "Avatar", add "Head" to it, and a hat to "Head". With another model you may have to move the hat.
- **An object in the character's hand:** select "Avatar", add "Hand" to it, and a model to "Hand", see [Hands](tracking.md#hands).
- **What the model cannot do** is written in the inspector under the fields, for example "This character does not have: smile". Models with ARKit expressions ("Perfect Sync") repeat the face in more detail.

A webcam sees the turn of the head, the mouth, blinking and eyebrows well. Squinting, cheeks and the difference between the halves of the face are worse, and the tongue and body are not tracked. For good arm movements, keep your whole hands in the frame and in good light, see [Hands](tracking.md#hands).
If a calm face looks like a smile or the character looks to the side, [calibrate](tracking.md#objects-follow-the-face).

## Mouth driven by voice

The camera does not see the mouth in bad light or behind a hand. Then the microphone can move it.

- **3D avatar:** select "Avatar" and choose "Camera and microphone" in the "Mouth" field. The mouth follows whichever is stronger, the lips or the voice. With "Microphone" the camera does not affect the mouth.
  The shape of the mouth follows the vowels, the smile and the eyes stay with the camera.
- **2D avatar:** in the link of the "Visible" field of the pictures with the open and closed mouth, replace the "Mouth open" channel with "Mouth by camera or voice".

The loudness adapts to the noise of the room and to your voice. The "Voice" group in the "Tracking" panel shows live values and tells why there is no voice.
Music from speakers and other people's speech move the mouth too: headphones help.

The microphone is open only while the voice is needed by the scene on the air, an event, a script, the open "Voice" group or the [sound nodes](voice.md).
Moving the mouth does not record the sound or send it anywhere. It leaves vtube-studio only if you turn that on, see [Privacy](voice.md#privacy).
Another microphone or "Off" is chosen in "Settings" → "Microphone on this computer".
