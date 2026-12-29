# Keyboard shortcuts

On macOS, use `Cmd` instead of `Ctrl`. The keys work on the open tab while no input field has the focus.
Undo is shared by the graph, the scenes and the events. A key assigned to an event takes priority over the keys of the editor.

"Pipeline":

| Keys | Action |
|---|---|
| `Shift+A` | add a node (a menu with search; `Tab` and `Shift+Tab` switch its categories) |
| `M` | mute or unmute the selected nodes: video or a mask passes through them unchanged |
| `X`, `Delete` | delete the selected nodes with their links |
| `Ctrl+X` | delete the selected nodes and connect their neighbors directly |
| `Alt+D` | take the selected nodes out of the chain and connect their neighbors directly |
| `Ctrl` + right mouse button | draw the knife across links and delete them |
| `Alt` while dragging a node | do not insert the node into the link under it |
| `Shift+D` | duplicate the selected nodes |
| `Ctrl+J`, `Alt+P` | put a frame around the selected nodes, take them out of the frame |
| `F2` | rename the selected frame |

"Scene":

| Keys | Action |
|---|---|
| `W`, `E`, `R` | move, rotate, scale |
| `Ctrl` while dragging | change in steps: 5 cm, 15°, 0.1 |
| `Esc` while dragging | put it back |
| `F` | show the selected object |
| right mouse button | look around; with `W`, `A`, `S`, `D`, `Q`, `E` fly, with `Shift` faster |
| middle mouse button, wheel | orbit (with `Shift`, pan), closer and farther |
| `X`, `Delete` | delete the object with everything inside it |
| `Shift+D` | duplicate the object with everything inside it |
| `F2` | rename the object |

"Scene", while a pose of an avatar is edited:

| Keys | Action |
|---|---|
| `W`, `E` | move the hips, turn a bone |
| `Esc` | choose no bone |
| `Ctrl+Z`, `Ctrl+Shift+Z` | undo, redo a step of the pose |

"Scene", when the cursor is in the code of a script:

| Keys | Action |
|---|---|
| `Ctrl+S` | save only this script |
| `Ctrl+Z`, `Ctrl+Shift+Z` | undo, redo an edit of the text |
| `Ctrl+F`, `Enter`, `Shift+Enter` | search, next and previous match |
| `Esc` | close the search |

"Events":

| Keys | Action |
|---|---|
| `X`, `Delete` | delete the event |
| `Shift+D` | duplicate the event |

On all tabs:

| Keys | Action |
|---|---|
| `Ctrl+Z`, `Ctrl+Shift+Z` | undo, redo |
| `Ctrl+S` | save the project |
| `F3` | FPS and latency over the preview |
| `Ctrl+P` | go to a scene, an object, a node, an event or a script by its name |
| `Ctrl+Shift+P` | command palette |

## Command palette

`Ctrl+P` opens a search field over the editor. Type a part of a name, choose with the arrows and press `Enter`, or click a line.
`Esc` closes it. Several words narrow the search, and letters of a name in the right order are enough: `bblr` finds "Background blur".

`Ctrl+Shift+P`, or `>` at the beginning of the text, finds commands instead: add a node or an object, start the outputs, take a photo,
run an event, play a pose or a sound. The keys of a command are shown next to it. The list has only what can be done now:
"Delete the object" needs a selected object on the "Scene" tab.

Commands with the mark "On air" change the running outputs at once. What they show or play is not saved in the project;
"Reset what events, scripts and commands changed" takes it back.

Both are in the menu of the project name too.
