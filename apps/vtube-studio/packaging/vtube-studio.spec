# PyInstaller: vtube-studio with its own Python. On Windows and Linux it is a folder that the
# installer carries, on macOS one executable. Run it through scripts/build_binary.sh, which
# first puts the Godot export and the MediaPipe models into build/bundle.
# ruff: noqa: F821  (Analysis, PYZ, EXE and SPECPATH come from PyInstaller)

import os
import re
import sys
from pathlib import Path

from PyInstaller.utils.hooks import collect_data_files, collect_dynamic_libs, collect_submodules

APP = Path(SPECPATH).parent
BUNDLE = Path(os.environ.get("VTUBE_BUNDLE_DIR", APP / "build" / "bundle"))

for required in (BUNDLE / "godot", BUNDLE / "models"):
    if not required.is_dir():
        raise SystemExit(f"{required} is missing, build with scripts/build_binary.sh")

VERSION_FILE = BUNDLE / "version.txt"  # like 0.1.0+a021223
if not VERSION_FILE.is_file():
    raise SystemExit(f"{VERSION_FILE} is missing, build with scripts/build_binary.sh")
VERSION = VERSION_FILE.read_text(encoding="utf-8").strip()


def windows_version_info():
    """What Windows shows in Properties > Details of the file."""
    from PyInstaller.utils.win32 import versioninfo as info

    numbers = (*map(int, re.match(r"(\d+)\.(\d+)\.(\d+)", VERSION).groups()), 0)
    strings = {
        "FileDescription": "vtube-studio",
        "FileVersion": VERSION,
        "ProductName": "vtube-studio",
        "ProductVersion": VERSION,
    }
    table = info.StringTable("040904B0", [info.StringStruct(*item) for item in strings.items()])
    return info.VSVersionInfo(
        ffi=info.FixedFileInfo(filevers=numbers, prodvers=numbers),
        kids=[
            info.StringFileInfo([table]),
            info.VarFileInfo([info.VarStruct("Translation", [0x0409, 1200])]),
        ],
    )


# The children run with `--run-module`, so PyInstaller does not see their imports.
hiddenimports = [
    "vtube_tracker.__main__",
    "vtube_output.__main__",
    "vtube_hotkeys.__main__",
    "vtube_voice.__main__",
    "vtube_mcp.__main__",
]
for package in (
    "vtube_tracker", "vtube_output", "vtube_hotkeys", "vtube_voice", "vtube_mcp", "vtube_protocol"
):
    hiddenimports += collect_submodules(package)
# Backends that these libraries pick at run time.
for package in ("pyvirtualcam", "cv2_enumerate_cameras"):
    hiddenimports += collect_submodules(package)
# Listed by name: importing pynput to find them fails on a machine without a display, as in CI.
for backend in ("darwin", "win32", "xorg", "uinput", "dummy"):
    hiddenimports += [f"pynput.keyboard._{backend}", f"pynput.mouse._{backend}"]
hiddenimports += [f"pynput._util.{name}" for name in ("darwin", "darwin_vks", "win32", "win32_vks", "xorg", "xorg_keysyms", "uinput")]
# MediaPipe Tasks loads its C library from this package through importlib.resources.
hiddenimports += ["mediapipe.tasks.c"]
binaries = collect_dynamic_libs("mediapipe")

datas = [
    (str(BUNDLE / "godot"), "godot"),
    (str(BUNDLE / "models"), "models"),
    (str(APP / "projects"), "projects"),
    (str(VERSION_FILE), "."),
    *collect_data_files("vtube_output"),
]
if sys.platform == "linux":
    # As data, so that PyInstaller does not mix them with the libraries of its own folder.
    datas.append((str(BUNDLE / "libraries"), "libraries"))

analysis = Analysis(
    [str(APP / "packaging" / "vtube_entry.py")],
    binaries=binaries,
    datas=datas,
    hiddenimports=hiddenimports,
    excludes=["tkinter", "pytest", "mypy", "ruff"],
    noarchive=False,
)
pyz = PYZ(analysis.pure)
name = os.environ.get("VTUBE_BINARY_NAME", "vtube-studio")
single_file = sys.platform == "darwin"
exe = EXE(
    pyz,
    analysis.scripts,
    *([analysis.binaries, analysis.datas] if single_file else []),
    [],
    exclude_binaries=not single_file,
    name=name if single_file else "vtube-studio",
    console=True,
    # Started from the menu, the application shows no console; in a terminal it prints as usual.
    hide_console="hide-early" if sys.platform == "win32" else None,
    icon=str(APP / "packaging" / "icon.ico") if sys.platform == "win32" else None,
    version=windows_version_info() if sys.platform == "win32" else None,
    upx=False,
    strip=False,
    # Unpacking into the user's temporary folder; children started from the executable reuse it.
    runtime_tmpdir=None,
)
if not single_file:
    COLLECT(exe, analysis.binaries, analysis.datas, name=name, upx=False, strip=False)
