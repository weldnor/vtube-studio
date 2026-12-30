# Installation

There are two ways: the installer for Windows and Linux, or [running from the source code](#requirements) on any system.

## Install with the installer

You need only a webcam and a graphics card with a current driver. The installer works for the current user, without administrator rights.
It is on the [releases page](https://github.com/weldnor/vtube-studio/releases), with the checksums in `SHA256SUMS`; you can also [build it](building.md).

| | Windows 10 and 11 | Linux, x86-64 |
|---|---|---|
| Install | run `vtube-studio-windows-x86_64-setup.exe`; if SmartScreen warns, "More info" and "Run anyway" | `sh vtube-studio-linux-x86_64.run` |
| Start | "vtube-studio" in the Start menu | "vtube-studio" in the menu of applications, or `~/.local/bin/vtube-studio` |
| Update | run the installer of the new version | the same |
| Remove | Settings → Apps → Installed apps → vtube-studio → Uninstall | "Uninstall vtube-studio" in the menu, or `~/.local/opt/vtube-studio/uninstall.sh` |
| Folder | `%LOCALAPPDATA%\Programs\vtube-studio` | `~/.local/opt/vtube-studio` |

Close the application before you update or remove it. When removing, you are asked whether to delete the settings, the downloaded models
and the unsaved copies of projects too; by default they stay. Your saved projects are never deleted. The virtual camera and the virtual
microphone are separate programs and stay installed.

- **Virtual camera:** if there is none, turn on "Virtual camera" and press "Install" on the card with the error. The application downloads
  OBS Studio (Windows, macOS) or installs `v4l2loopback` with `apt` (Ubuntu, Debian) and asks for the rights of an administrator. On macOS you
  also have to allow the camera extension in System Settings. Other Linux distributions need [their own package](#2-set-up-the-virtual-camera).
- **Linux:** glibc 2.39 or newer is needed (Ubuntu 24.04, Debian 13, Fedora 40) and a driver of the graphics card with Vulkan.
- **macOS** (Apple Silicon) has no installer, `vtube-studio-macos-arm64` is the application itself. It is not signed, allow it to run once in
  the terminal: `chmod +x vtube-studio-macos-arm64 && xattr -d com.apple.quarantine vtube-studio-macos-arm64`.

## Requirements

| | Windows | macOS | Linux |
|---|---|---|---|
| System | 64-bit Windows 10 or 11 | macOS 15 or newer, Apple Silicon only | x86-64, checked on Ubuntu 24.04 |
| Virtual camera | [OBS Studio](https://obsproject.com/) 28 or newer | OBS Studio 30 or newer | the `v4l2loopback` kernel module |
| Virtual microphone, only for [your voice in a call](voice.md) | [VB-CABLE](https://vb-audio.com/Cable/) | [BlackHole 2ch](https://existential.audio/blackhole/) | PipeWire or PulseAudio, no driver |

On every system you also need:

- **A webcam.** The "2D avatar" and "3D avatar" templates need it too: they follow your face.
- **A graphics card with Vulkan, Direct3D 12 or Metal** and a current driver: Godot draws with its Forward+ renderer.
- **[uv](https://docs.astral.sh/uv/).** It downloads Python 3.12 and the libraries by itself, you do not have to install Python.
- **[Godot 4.7](https://godotengine.org/download/archive/4.7.2-stable/)**, the standard build, not .NET. The project is made for 4.7, other versions are not checked.
- **[Git](https://git-scm.com/)** to get the code.
- **About 1 GB of disk space** and a network connection for the installation and the first start.

## 1. Install the programs

**Windows** (PowerShell):

```powershell
winget install --id Git.Git --exact
winget install --id astral-sh.uv --exact
winget install --id GodotEngine.GodotEngine --exact --version 4.7.2
winget install --id OBSProject.OBSStudio --exact
```

Open a new terminal afterwards, so that it sees the new programs. Without `--version`, winget installs a newer Godot.

**macOS** (with [Homebrew](https://brew.sh/)):

```bash
brew install git uv
brew install --cask obs
```

Download [Godot 4.7](https://godotengine.org/download/archive/4.7.2-stable/) and move `Godot.app` to "Applications": vtube-studio finds it there.

**Linux** (Ubuntu 24.04):

```bash
sudo apt install git curl libegl1 libgl1 libgles2 libglib2.0-0t64 libportaudio2 v4l2loopback-dkms
curl -LsSf https://astral.sh/uv/install.sh | sh
```

Download [Godot 4.7](https://godotengine.org/download/archive/4.7.2-stable/), unpack it and put the file into `PATH` under the name `godot`,
for example as `~/.local/bin/godot`.

If Godot is somewhere else, give its location with `--godot <path>` or in the `GODOT` environment variable.

## 2. Set up the virtual camera

The application can do this: when the driver is missing, turning on "Virtual camera" shows an "Install" button (on Linux, with `apt` only).
To do it yourself:

- **Windows and macOS:** start OBS once, press "Start Virtual Camera", then "Stop Virtual Camera", and close OBS.
  On macOS, allow the system extension when the system asks for it.
- **Linux:** load the module. This has to be repeated after a reboot:
  ```bash
  sudo modprobe v4l2loopback devices=1 video_nr=10 card_label="vtube-studio" exclusive_caps=1
  ```

You can skip this step and try the application with `--dry-run-output`, without a virtual camera.

## 3. Set up the virtual microphone (optional)

Only the "Virtual microphone" output needs it, see [Voice](voice.md). Everything else works without it.

- **Windows:** download VB-CABLE from [vb-audio.com/Cable](https://vb-audio.com/Cable/), extract all the files, run `VBCABLE_Setup_x64.exe`
  as administrator, install the driver and restart the computer. In Zoom, the microphone is "CABLE Output".
- **macOS:** install BlackHole 2ch and restart the computer. In Zoom, the microphone is "BlackHole 2ch".
  ```bash
  brew install --cask blackhole-2ch
  ```
- **Linux:** vtube-studio makes the device itself and removes it on exit. It only needs the tools of the sound system. In Zoom,
  the microphone is "vtube-studio microphone".
  ```bash
  sudo apt install pipewire-bin pulseaudio-utils
  ```

VB-CABLE and BlackHole are made by other people, and vtube-studio does not contain them:

- **VB-CABLE** is donationware of VB-Audio: it is free to try and use at home, and the author asks for a payment if you find it useful.
  Professional use, also in a company or a school, needs a [license](https://vb-audio.com/Services/licensing.htm).
- **BlackHole** is free software of Existential Audio under [GPL-3.0](https://github.com/ExistentialAudio/BlackHole).

## 4. Get the code and start

```bash
git clone https://github.com/weldnor/vtube-studio.git
cd vtube-studio/apps/vtube-studio/python
uv run vtube
```

The first start takes longer: uv downloads Python and the libraries, Godot imports the project, and the models for the face, the hands and
the person mask (up to 34 MB) are downloaded when they are first needed. After that, the network is not needed.
The [voice changer](voice.md#another-voice) and the [noise removal](voice.md#noise) download their models separately, after you agree.

## 5. Check that it works

![The start screen: a new project on the left, recent projects on the right](images/start.png)

1. On the start screen, choose the "Background blur" template and press "Create project".
2. If the preview shows another camera or none, choose yours in the "Device" list of the "Camera" node. On macOS, allow the terminal to use the camera.
3. Press "Start all" and choose the virtual camera in Zoom: "OBS Virtual Camera" on Windows and macOS, "vtube-studio" on Linux.

If something is wrong:

- **"Godot 4 was not found"**: open a new terminal or use `--godot <path>`.
- **The virtual camera does not turn on:** the "Outputs" list shows the setup steps and "Check again". Close OBS if its virtual camera is on.
- **The virtual microphone does not turn on:** its error in the "Outputs" list names what to install. After installing VB-CABLE or BlackHole, restart the computer.
- **The camera does not open:** close other programs that use it. `uv run vtube-tracker --list-cameras` shows the cameras.

To update the source code, run `git pull` and start the application again.
