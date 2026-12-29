# Events

An event changes the scene by itself when something happens. The "Events" tab reads from top to bottom: "When", "How" (for how long) and "Do".

1. Press "Add event" and name the event.
2. Choose the cause in "When". For a key, click the "Key" field and press the combination, `Esc` cancels.
3. Choose the mode in "How" and add actions with the "Add action" button.
4. Press "Test": the actions run on the air without the cause. "Reset" brings back everything that events have changed.

| Cause ("When") | When it fires |
|---|---|
| "Key" | a key is pressed in the application window while no input field has the focus; with "Works in any app", in any window |
| "Smile", "Open mouth", "Raised eyebrows" | the expression stays above the "Level" threshold for 0.15 s |
| "Wink with the left eye", "Wink with the right eye" | one eye is closed; ordinary blinking does not count. Left and right are yours |
| "Loud voice" | the voice in the microphone stays above "Level" for 0.15 s; it works without a camera too. While such an event is on, the [microphone](voice.md) is open |
| "Gesture" | a hand shows the chosen "Gesture" longer than "Hold": open palm, finger up ("Pointing up"), "V", thumb up or down, fist, pinch. "Hand" is the left one, the right one, any or both at once. If a gesture is recognized by accident, raise "Level" or "Hold" |
| "Face appears", "Face is lost" | the face appeared in the frame or was gone for half a second |
| "Scene is shown" | the scene went on the air |
| "Timer" | once in the given number of seconds |
| "Signal" | another event sent a signal with this name |

| Mode ("How") | What happens |
|---|---|
| "Once" | the changes stay until "Reset" or another event |
| "While it lasts" | while the key, the smile or another cause is held |
| "For a time" | for the given time; a repeat starts the time again |
| "Toggle" | the first time turns it on, the second time turns it off |

Actions: show or hide an object, play a clip of a model, [move an avatar](avatars.md#poses-and-animations), show a camera or a scene, change the parameters of a node, mute or unmute it, play a sound, play or stop a "Sound" object, send a signal.
"While on air" limits the event to one scene.

- **Everything is temporary:** events do not change the project file or the `Ctrl+Z` history. If you change the same field yourself, your value stays.
- **The threshold of an expression** is set with the "Live" scale on the right: the bar is your expression or voice now, the mark is the threshold. The mouth opens often in a conversation,
  so set a higher threshold for "Open mouth" and choose "While it lasts".
- **"Play a sound"** plays a WAV, OGG or MP3 file into the "Sounds" node, "Volume" is in decibels. The sound is heard only if the node is linked to "Voice output" and the
  virtual microphone or "Monitor" is on; otherwise "Recent" says so once. See [Voice](voice.md).
- **"Play or stop a Sound object"** controls a [sound of the scene](scenes.md#sounds) while the scene is on the air. "Play" starts it from the beginning.
  With "While it lasts", "For a time" and "Toggle" the sound ends together with the event.
- **The "Recent" list** shows the latest events that fired, and errors. Events that start each other in a circle are turned off; "Reset" turns them on again.
- **When you delete** an object, a scene or a node, the actions with it are deleted too. The application tells you about it, and `Ctrl+Z` brings everything back together.

In the example `projects/new-year.vtube`, `F8` shows sparks and a greeting for 6 seconds, a smile shows the beard, and the greeting appears every 5 minutes.

## Keys in any application

With "Works in any app" the key works while the Zoom window is active. It needs `Ctrl`, `Alt` or `Cmd`, or one of `F1`–`F24`, otherwise the event would fire while you type.

- **What the application listens to:** while the project has such an event, a separate process, `vtube-hotkeys`, gets key presses from the system. It tells the application
  only about the assigned combinations; it does not store, send or log the others. Without such events there is no process.
- **macOS** requires permission: "System Settings" → "Privacy & Security" → "Accessibility" and "Input Monitoring". Turn on the program that
  started the application (for example, Terminal) and start it again.
- **Linux:** works in an X11 session. Under Wayland, programs do not see the keys of others, so such events work only in the application window.

If the system does not allow the keys, the "Events" tab tells why and what to do, and the key still works in the application window.
