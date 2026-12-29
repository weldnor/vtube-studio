# vtube-studio

A simple but flexible cross-platform application for streaming from a webcam:
background blur, 3D objects on the head and in the room (for example, a Santa hat and a Christmas tree), effects built from nodes,
and output to a **virtual camera** that Zoom in the browser can see.

Stack: **Python + uv** (camera, MediaPipe, output through pyvirtualcam) and **Godot 4** (shaders, 3D scene, nodes).

> Status: the MVP (background blur and a hat), the node editor and the scene editor are done, testing on Windows, macOS and Linux is under way.

![The "Pipeline" tab: the node graph on the left, the preview and the outputs on the right](docs/images/pipeline.png)

| Scene editor | 3D avatar |
|---|---|
| ![The "Scene" tab with a Santa hat, a beard, a Christmas tree and snow](docs/images/scene.png) | ![The "Scene" tab with a 3D character](docs/images/avatar-3d.png) |

The webcam picture in the screenshots is drawn. The 3D character is Godette by SirRichard94 and Lyuma,
[CC BY 3.0](https://creativecommons.org/licenses/by/3.0/).

## Quick start

Installers for Windows and Linux and a file for macOS are on the [releases page](https://github.com/weldnor/vtube-studio/releases):
they need only a webcam and a graphics card, see [Installation](docs/installation.md#install-with-the-installer). To run from source:

You need a webcam, a graphics card with Vulkan, Direct3D 12 or Metal, [Git](https://git-scm.com/), [uv](https://docs.astral.sh/uv/),
[Godot 4.7](https://godotengine.org/download/archive/4.7.2-stable/) and a virtual camera: [OBS Studio](https://obsproject.com/) on Windows
and macOS, `v4l2loopback` on Linux. [Installation](docs/installation.md) has the commands for each system, the setup of the virtual camera and troubleshooting.

```bash
git clone https://github.com/weldnor/vtube-studio.git
cd vtube-studio/apps/vtube-studio/python
uv run vtube                                     # start screen
uv run vtube --project projects/new-year.vtube   # open a project and start its outputs at once
uv run vtube --dry-run-output                    # without a virtual camera
```

On the start screen, choose a template and press "Create project", then "Start all", and choose the virtual camera in Zoom.

## Documentation

| Using | |
|---|---|
| [Installation](docs/installation.md) | requirements, virtual camera setup, first start, troubleshooting |
| [Projects](docs/projects.md) | templates, saving, files and assets, moving to another computer |
| [Node editor](docs/editor.md) | the graph, an example from scratch, background replacement, masks, color, photos and videos |
| [Scenes](docs/scenes.md) | 3D objects, images, texts, cameras, motion |
| [Face and hand tracking](docs/tracking.md) | objects that follow the face and hands, calibration |
| [Avatars](docs/avatars.md) | 2D and 3D characters, mouth driven by voice |
| [Voice](docs/voice.md) | sound nodes, voice effects, the virtual microphone |
| [Events](docs/events.md) | changes on a key, a smile, a gesture or a timer |
| [Scripts](docs/scripts.md) | behavior in Lua |
| [Keyboard shortcuts](docs/shortcuts.md) | all the keys of the editor |
| [Settings](docs/settings.md) | settings of the computer, not of the project |
| [Virtual camera](docs/virtual-camera.md) | transparent background for OBS, testing without Zoom |
| [Control through MCP](docs/mcp.md) | editing the project with Claude Code and other AI assistants |

| Developing | |
|---|---|
| [Development](docs/development.md) | tests, versions and releases |
| [Installers](docs/building.md) | how the installers for Windows and Linux and the file for macOS are built |

## How it works

```
webcam → vtube-tracker (Python) → Godot (blur + 3D) → vtube-output (Python) → virtual camera → Zoom
```

## Structure

```
apps/
  vtube-studio/   the application
    python/       uv workspace: vtube-protocol, vtube-tracker, vtube-output, vtube-hotkeys, vtube-voice, vtube-launcher, vtube-mcp
    godot/        Godot 4 project
    projects/     example projects (.vtube)
    scripts/      helper scripts and CI checks
  camera-test/    test page: shows the picture of the virtual camera
docs/             documentation and screenshots
.backlog/         findings for later (backlog CLI, the rules are in AGENTS.md)
```
