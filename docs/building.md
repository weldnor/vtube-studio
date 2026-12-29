# Single-file build

The application can be built into one executable file for each OS. It contains Python with the libraries, the Godot export,
example projects and the MediaPipe models. The user does not need Python, uv or Godot, nor a network connection at the first start.
The virtual camera is still [set up separately](installation.md#2-set-up-the-virtual-camera).

```bash
apps/vtube-studio/scripts/build_binary.sh
# → apps/vtube-studio/dist/vtube-studio-linux-x86_64, vtube-studio-windows-x86_64.exe or vtube-studio-macos-arm64
```

The script builds only for the OS it runs on (PyInstaller cannot build for another one). It needs uv and,
if `godot/export/<OS>/` has no export yet, Godot 4.7 with export templates in `PATH`. On Windows, run it from Git Bash.
The "Release build" workflow builds for all three systems: on a `v*` tag or by hand (Actions → Release build → Run workflow);
the files are in the artifacts of the run, it does not publish a release.

`--version` shows the version of the file, on Windows the file properties do too (more in [Version](development.md#version)).

The file has the same flags as `uv run vtube`: `vtube-studio-linux-x86_64 --project projects/new-year.vtube`.
The MCP server starts from the same file: `vtube-studio-linux-x86_64 --run-module vtube_mcp`.

- **Every start** takes a few seconds: the file unpacks itself into a temporary folder and deletes it on exit.
  If `/tmp` is mounted with `noexec`, give it another folder: `TMPDIR=~/.cache/vtube-tmp`.
- **Linux:** the system libraries `libegl1`, `libgl1`, `libgles2` and `libportaudio2` are needed, as when running from source.
- **macOS:** the file is only for Apple Silicon and is not signed. macOS blocks it at the first start: open it with "Open" in the context menu
  or run `xattr -d com.apple.quarantine vtube-studio-macos-arm64`. Camera access is requested for the terminal.
