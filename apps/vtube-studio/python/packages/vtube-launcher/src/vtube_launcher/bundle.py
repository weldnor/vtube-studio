"""The build for users: Python, the Godot export and the models without anything to install.

The files are in `sys._MEIPASS`. On Windows and Linux it is a folder next to the installed
executable. On macOS the build is one file, and PyInstaller unpacks it into a temporary folder on
every start. The children are started from the same executable with `--run-module`; PyInstaller lets
them reuse the folder of the parent instead of unpacking it again.
"""

from __future__ import annotations

import os
import runpy
import stat
import sys
from pathlib import Path

RUN_MODULE = "--run-module"
MUTEX = "vtube-studio-running"  # AppMutex in packaging/windows/vtube-studio.iss
# Modules that the build can run instead of `python -m <module>`.
MODULES = ("vtube_tracker", "vtube_output", "vtube_hotkeys", "vtube_voice", "vtube_mcp")


def frozen() -> bool:
    return bool(getattr(sys, "frozen", False))


def bundle_dir() -> Path | None:
    """Folder with the files of the build, or None when running from the sources."""
    folder = getattr(sys, "_MEIPASS", None)
    return Path(folder) if frozen() and folder else None


def python_command(module: str) -> list[str]:
    """Command that runs `python -m <module>` here and in the build."""
    if frozen():
        return [sys.executable, RUN_MODULE, module]
    return [sys.executable, "-m", module]


def bundled_godot(folder: Path | None = None) -> Path | None:
    """The Godot export packed into the build, made executable if it is not."""
    folder = folder or bundle_dir()
    if folder is None:
        return None
    godot = folder / "godot"
    for candidate in (
        godot / "vtube-studio.exe",
        godot / "vtube-studio.x86_64",
        godot / "vtube-studio.app" / "Contents" / "MacOS" / "vtube-studio",
    ):
        if candidate.is_file():
            if sys.platform != "win32" and not os.access(candidate, os.X_OK):
                candidate.chmod(candidate.stat().st_mode | stat.S_IXUSR)
            return candidate
    return None


def hold_mutex() -> None:
    """Tell the Windows installer and uninstaller that the application is running: they do not
    replace its files then. Windows frees the mutex when the process ends."""
    if sys.platform == "win32":
        import ctypes

        ctypes.WinDLL("kernel32").CreateMutexW(None, False, MUTEX)


def run_module(argv: list[str]) -> int:
    """`<executable> --run-module <module> [arguments]`: run the module like `python -m`."""
    if len(argv) < 3 or argv[2] not in MODULES:
        print(f"usage: {Path(argv[0]).name} {RUN_MODULE} {{{','.join(MODULES)}}} ...")
        return 2
    sys.argv = [argv[2], *argv[3:]]
    try:
        runpy.run_module(argv[2], run_name="__main__", alter_sys=True)
    except SystemExit as done:
        code = done.code
        if code is None or isinstance(code, int):
            return code or 0
        print(code, file=sys.stderr)
        return 1
    return 0
