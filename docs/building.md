# Installers

For the user the application is one file: an installer on Windows and Linux, an executable on macOS. It contains Python with the
libraries, the Godot export, example projects, the MediaPipe models and, on Linux, the system libraries that a desktop
may lack. The user does not need Python, uv or Godot, nor a network connection. How to install, update and remove it: [Installation](installation.md#install-with-the-installer).

```bash
apps/vtube-studio/scripts/build_binary.sh
```

| System | Result in `apps/vtube-studio/dist/` | |
|---|---|---|
| Windows | `vtube-studio-windows-x86_64-setup.exe` | [Inno Setup](https://jrsoftware.org/isinfo.php), `packaging/windows/vtube-studio.iss` |
| Linux | `vtube-studio-linux-x86_64.run` | a shell script with an archive, `packaging/linux/` |
| macOS | `vtube-studio-macos-arm64` | one executable without an installer |

The script builds only for the OS it runs on (PyInstaller cannot build for another one). It needs uv and,
if `godot/export/<OS>/` has no export yet, Godot 4.7 with export templates in `PATH`. On Windows, run it from Git Bash; it downloads
Inno Setup into `build/` by itself. On Linux, it copies system libraries of this computer and names those that have to be installed first.
Before it makes the installer, it runs `--check`: the models, the output and Godot start for a moment.

`scripts/test_installer.sh` installs the result, starts it, updates and removes it. On Linux it uses a temporary home folder, on Windows
it changes the current account and therefore runs only in CI.

The "Release build" workflow builds and tests all of them: on a `v*` tag or by hand (Actions → Release build → Run workflow, where
macOS can be left out), and for Windows and Linux in a pull request that changes the packaging.
On a tag it publishes them as a [release](development.md#version), otherwise the files are only in the artifacts of the run.

## The application

`--version` shows the version, on Windows the file properties do too (more in [Version](development.md#version)).
The installed application has the same flags as `uv run vtube`: `vtube-studio --project projects/new-year.vtube`.
The MCP server starts from the same file: `vtube-studio --run-module vtube_mcp`.
The command is `~/.local/bin/vtube-studio` on Linux and `%LOCALAPPDATA%\Programs\vtube-studio\vtube-studio.exe` on Windows.

- **Windows:** the installer is not signed, SmartScreen warns about it: "More info", then "Run anyway".
- **macOS:** the file is only for Apple Silicon and is not signed. Camera access is requested for the terminal.
  Every start takes a few seconds: the file unpacks itself into a temporary folder and deletes it on exit.
  If `/tmp` is mounted with `noexec`, give it another folder: `TMPDIR=~/.cache/vtube-tmp`.
- **Linux:** libraries of the system are always preferred to those in the build.
