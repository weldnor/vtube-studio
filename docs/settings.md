# Settings

What belongs to the computer and not to the project is in the "Settings" window: the gear icon in the header of the editor, the
"Settings" button on the start screen, or `Ctrl+,` (`Cmd+,` on macOS). Changes are saved at once.

| Setting | What it does |
|---|---|
| Folder for new projects | the folder that the start screen offers for a new project ("Documents" by default) |
| Open the last project at start | open the last project at once instead of the start screen |
| Start outputs when a project opens | turn on the outputs when a project without errors opens |
| Interface size | the scale of the interface, 100–200 % |
| Camera on this computer | a camera instead of the one saved in the project; the project does not change |
| Microphone on this computer | the microphone that moves the character's mouth and feeds the "Microphone" node: the system one, a chosen one or "Off". The node has the same list. When its sound leaves the application: [Privacy](voice.md#privacy) |
| Virtual camera › Device | which virtual camera gets the picture, for example `Unity Video Capture` or `/dev/video10`; empty means the first one found |
| Let AI assistants edit the project, MCP port, Tracker port, Output port | take effect after a restart; the flags of `vtube` take priority |

The file is `settings.json` in `%APPDATA%\vtube-studio` (Windows), `~/Library/Application Support/vtube-studio` (macOS)
or `~/.config/vtube-studio` (Linux); for another file, use `uv run vtube --settings <file>`.
