# Single-file build

The application can be built into one executable file for each OS. It contains Python with the libraries, the Godot export,
example projects, the MediaPipe models and, on Linux, the system libraries that a desktop may lack. The user does not need Python, uv or Godot,
nor a network connection at the first start.

The only part that cannot be inside is the driver of the virtual camera: the system has to load it. If there is none, turn on "Virtual camera"
and press "Install" on the card with the error. The application downloads OBS Studio (Windows, macOS) or installs `v4l2loopback` with `apt` (Ubuntu, Debian)
and asks for the rights of an administrator. On macOS you also have to allow the camera extension in System Settings.
Other Linux distributions need [their own package](installation.md#2-set-up-the-virtual-camera).

## Download

The files for each version are on the [releases page](https://github.com/weldnor/vtube-studio/releases), with their checksums in `SHA256SUMS`:

- **Windows:** `vtube-studio-windows-x86_64.exe`. It is not signed: if SmartScreen stops it, choose "More info", then "Run anyway".
- **macOS** (Apple Silicon): `vtube-studio-macos-arm64`. It is not signed, allow it to run once in the terminal:
  `chmod +x vtube-studio-macos-arm64 && xattr -d com.apple.quarantine vtube-studio-macos-arm64`.
- **Linux:** `vtube-studio-linux-x86_64`, after `chmod +x vtube-studio-linux-x86_64`.

## Build

```bash
apps/vtube-studio/scripts/build_binary.sh
# → apps/vtube-studio/dist/vtube-studio-linux-x86_64, vtube-studio-windows-x86_64.exe or vtube-studio-macos-arm64
```

The script builds only for the OS it runs on (PyInstaller cannot build for another one). It needs uv and,
if `godot/export/<OS>/` has no export yet, Godot 4.7 with export templates in `PATH`. On Windows, run it from Git Bash.
On Linux, it copies system libraries of this computer and names those that have to be installed first.
At the end it runs `--check`: the models, the output and Godot start for a moment.
The "Release build" workflow builds for all three systems. On a `v*` tag it publishes them as a [release](development.md#version);
started by hand (Actions → Release build → Run workflow), it only leaves them in the artifacts of the run.

## Use

`--version` shows the version of the file, on Windows the file properties do too (more in [Version](development.md#version)).

The file has the same flags as `uv run vtube`: `vtube-studio-linux-x86_64 --project projects/new-year.vtube`.
The MCP server starts from the same file: `vtube-studio-linux-x86_64 --run-module vtube_mcp`.

- **Every start** takes a few seconds: the file unpacks itself into a temporary folder and deletes it on exit.
  If `/tmp` is mounted with `noexec`, give it another folder: `TMPDIR=~/.cache/vtube-tmp`.
- **Linux:** glibc 2.39 or newer is needed (Ubuntu 24.04, Debian 13, Fedora 40) and a driver of the graphics card with Vulkan.
  Libraries of the system are always preferred to those in the file.
- **macOS:** the file is only for Apple Silicon and is not signed, see [Download](#download). Camera access is requested for the terminal.
