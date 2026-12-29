# Scripts

When the built-in motions and events are not enough, you can write behavior in [Lua](https://www.lua.org/manual/5.4/). A script is a `.lua` file in the project folder.
It is assigned to an object or to a scene, and `self` in it means that object or that scene. One file can be assigned to many: each has its own variables.

> **Open only your own projects.** The scripts of someone else's project start working as soon as it is opened. They have no access to files or the network,
> but this is no protection against malicious code.

1. On the "Scene" tab, select an object or "Scene settings" and press "New script" in the "Script" field. The file appears in the `scripts` folder,
   and the "Script" view with the code opens instead of the scene.
2. Change the code and press "Save script" or `Ctrl+S`. Until you save, the edits do not go on the air. "Save" in the header saves the project and all scripts.
3. Errors and the output of `print` are in the [log](editor.md#log) under the code, a click on an entry opens its line. A stopped script has a red icon in the tree.

You can also write in your own editor ("Open externally"): a saved file is applied by itself in 1–2 seconds.

| Script function | When it is called |
|---|---|
| `start()` | the scene went on the air, the script was saved or "Reset" was pressed |
| `update(dt)` | before every frame; `dt` is the seconds since the last frame |
| `on_key(key)` | a key is pressed in the application window while no input field has the focus; `key` is, for example, `"F5"` or `"Ctrl+K"` |
| `on_event(name, data)` | a signal came from an event or another script |

| What is available | What it is |
|---|---|
| `self`, `scene`, `object("tree")` | the owner of the script, its scene and an object of this scene by `id`. Fields are named as in the project file: `position`, `rotation`, `scale`, `visible`, and `background`, `ambient`, `camera_time` for a scene |
| `node("blur")` | a node of the graph by `id`: its parameters and `enabled` |
| `head` | the head in the scene: `visible`, `position`, `rotation`; read-only |
| `tracking.mouth_open` | a face channel, a number; read-only. The hint in the "Tracking" panel shows the names: `head_turn`, `head_nod`, `head_tilt`, `head_x`, `head_y`, `head_near`, `face`, `mouth_open`, `smile`, `brows`, `blink`, `blink_left`, `blink_right`, `look_x`, `look_y` and the 51 movements of "Detailed", for example `jawOpen` |
| `tracking.voice` | the voice, a number; read-only. There are also `talk`, `voice_aa`, `voice_ih`, `voice_ou`, `voice_ee`, `voice_oh`. The microphone opens only if the text of the script has `tracking.voice` or `tracking.talk` |
| `tracking.hand_left_fist` | a hand channel, a number; read-only. It starts with `hand_left_` or `hand_right_` and ends with `seen`, `x`, `y`, `tilt`, `near`, `fist`, `pinch`, `thumb`, `index`, `middle`, `ring`, `pinky`, `palm`, `point`, `victory`, `thumb_up`, `thumb_down`. Write the whole name: hands are tracked only if the text of the script has `tracking` and `hand_` |
| `show_scene("break")`, `show_camera("side")` | show a scene, show a camera of this scene |
| `sound.play("assets/bell.ogg", -6)` | play a WAV, OGG or MP3 file from the project folder into the "Sounds" node; the second value is the volume in decibels, 0 without it. It is heard only if the node is linked to "Voice output" and the virtual microphone or "Monitor" is on |
| `send("name", data)` | send a signal to events and all scripts |
| `object("tree"):shake(5)` | call the `shake` function of another object's script and get its answer; functions of the scene script are `scene:shake(5)` |
| `self:emit("hit", data)` | send a signal on behalf of the object: only those connected to it get it |
| `object("tree"):connect("hit", handler)` | call the `handler` function when the object sends the signal; `disconnect` with the same values disconnects |
| `object("timer"):start(3)`, `:stop()`, `:is_stopped()` | a timer: start it (without a number, for "Wait time"), stop it, ask for its state; `time_left` is how many seconds are left |
| `object("music"):play()`, `:stop()`, `:is_playing()` | a "Sound" object: play it from the beginning, stop it, ask for its state, see [Sounds](#sounds) |
| `self.bones.Head.rotation` | the turn that the script adds to a bone of an avatar, see [Bones and poses](#bones-and-poses) |
| `object("avatar"):play("assets/wave.vrma")`, `:stop()` | play a pose or an animation of an avatar once, end it. `pose` is the field with the one that it keeps |
| `print(...)` | write to the log |

Of the Lua libraries there are `math`, `string` and `table`. The `id`s of objects and nodes are in the `.vtube` file.

Swaying, on any object:

```lua
local time = 0
local home = self.position

function update(dt)
  time = time + dt
  self.position.y = home.y + math.sin(time * 2) * 5
end
```

Inertia of a pom-pom, on an object inside "Head": it lags behind the head and catches up with it.

```lua
local home = self.position
local x, y = head.position.x, head.position.y

function update(dt)
  local step = 1 - math.exp(-8 * dt)
  x = x + (head.position.x - x) * step
  y = y + (head.position.y - y) * step
  self.position.x = home.x + (x - head.position.x) * 0.5
  self.position.y = home.y + (y - head.position.y) * 0.5
end
```

Keys for nodes, on a scene: `F5` blurs the background more and turns on the snow, `F6` turns the blur on and off.

```lua
function on_key(key)
  if key == "F5" then
    node("blur").radius = 40
    object("snow").visible = true
  elseif key == "F6" then
    node("blur").enabled = not node("blur").enabled
  end
end
```

## Timers and connected objects

Objects communicate as in Godot: one sends a signal, others connect to it. A timer is the "Timer" object ("Add object" → "Timer"). It has no picture,
and it sends the `timeout` signal when the time is up. "Wait time" is the period in seconds, "One shot" means to fire once, "Autostart" means to start together with the scene;
without it the timer waits for `start()`.

A blinking lamp, on a "Light" object: the timer with the `id` `timer` switches it, and the lamp announces it with a signal.

```lua
local timer = object("timer")
local is_bright = false

timer:connect("timeout", function()
  is_bright = not is_bright
  self.energy = is_bright and 3 or 0.5
  self:emit("blinked", is_bright)
end)

function start()
  timer:start(0.5)
end
```

The second lamp shines when the first one (`id` `box`) goes dim:

```lua
object("box"):connect("blinked", function(is_bright)
  self.energy = is_bright and 0.5 or 3
end)
```

- Functions and signals work inside one scene and run at once. For other scenes there is `send`.
- You can pass numbers, texts, `true`, `false` and tables of them. The receiver sees a copy.
- A call is written with a colon. If the called function fails, its script stops, and the caller gets `nil`.
- By the time of `start()` all scripts of the scene are loaded, so it can call the functions of any object.

## Sounds

`sound.play` plays a file once and forgets it. A [sound of the scene](scenes.md#sounds) can be stopped, repeated and changed while it plays.
It sends the `finished` signal when the file ends by itself; a sound with "Loop" has no end.

Music that gets quieter while you talk, on a scene with a sound whose `id` is `music`:

```lua
local music = object("music")

function update(dt)
  local wanted = tracking.voice > 0.3 and -20 or -6
  music.volume = music.volume + (wanted - music.volume) * math.min(dt * 4, 1)
end
```

One sound after another:

```lua
object("intro"):connect("finished", function()
  object("music"):play()
end)
```

## Bones and poses

A script of an "Avatar" object, or `object("avatar")` in another script, can turn single bones. The turn is **added** to what the tracking and the pose do,
so the character goes on following you. Hats and things in the hands move together with the bones.

The rotation is in degrees, inside of the bone above: `x` bends forward, `y` turns to the left hand of the character, `z` tilts to its right shoulder. `nil` takes the turn away.
A character is in a T pose at first, so `z = 70` raises its hanging left arm to the side, and `z = -70` the right one.

This nods to music or a voice, and `F5` waves:

```lua
local time = 0

function update(dt)
  time = time + dt
  self.bones.Head.rotation = {x = math.sin(time * 6) * 8 * tracking.voice, y = 0, z = 0}
end

function on_key(key)
  if key == "F5" then
    self:play("builtin:poses/wave.vrma")
  elseif key == "F6" then
    self.pose = self.pose == "" and "builtin:poses/sit.vrma" or ""
  end
end
```

The bones are `Hips`, `Spine`, `Chest`, `UpperChest`, `Neck`, `Head`, and with `Left` or `Right` before the name `Shoulder`, `UpperArm`, `LowerArm`, `Hand`, `UpperLeg`, `LowerLeg`, `Foot`, `Toes`, `Eye`,
and the fingers: `ThumbMetacarpal`, `ThumbProximal`, `ThumbDistal`, then `Index`, `Middle`, `Ring` and `Little` with `Proximal`, `Intermediate` and `Distal`, for example `LeftIndexProximal`.
A bone that the character does not have is ignored.

## Good to know

- **Everything is temporary,** as with events: the project file and `Ctrl+Z` do not change. `self.scale = nil` takes away the change made by this script.
  "Reset" brings everything back and starts the scripts again.
- **Scripts work while their scene is on the air.** When it is hidden, its changes are taken away, and changes of nodes stay until "Reset".
- **An error or a call longer than 0.1 s** stops only this script, the video goes on. The last values stay on the air until you fix the file
  or press "Reset". If the saved text has a syntax error, the previous version keeps working.
- **A key in any application:** make a "Key" event with "Works in any app" and an action that sends a signal, and catch it in `on_event`.
- **`enabled`** rebuilds the graph, do not change it every frame.
