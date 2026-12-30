"""System libraries on Linux for the children of the packaged build.

The build carries a reserve of libraries that a computer may lack. A library of the system always
wins, because the drivers of the graphics card are made for it, so only the missing ones are used.
"""

from __future__ import annotations

import logging
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

from . import bundle

log = logging.getLogger("vtube.launcher")

RESERVE = "libraries"  # the same name in scripts/build_binary.sh and vtube-studio.spec
PATH = "LD_LIBRARY_PATH"


def system_libraries() -> dict[str, Path]:
    """The 64-bit libraries that the dynamic linker finds, by name."""
    ldconfig = shutil.which("ldconfig") or "/sbin/ldconfig"
    try:
        result = subprocess.run(
            [ldconfig, "-p"], check=False, capture_output=True, text=True, timeout=10
        )
    except (OSError, subprocess.TimeoutExpired):
        return {}
    # The first of several is the one that the linker takes.
    found: dict[str, Path] = {}
    for name, path in re.findall(
        r"^\s*(\S+) \(.*x86-64.*\) => (\S+)$", result.stdout, re.MULTILINE
    ):
        found.setdefault(name, Path(path))
    return found


def use_missing(folder: Path) -> Path | None:
    """A folder with only the libraries of the reserve that the system lacks."""
    available = system_libraries()
    reserve = folder / RESERVE
    missing = [path for path in sorted(reserve.glob("*.so*")) if path.name not in available]
    used = folder / f"{RESERVE}-used"
    # The folder stays between the starts, and the user may have installed a library since the last.
    for link in used.glob("*.so*"):
        if link.name in available:
            link.unlink(missing_ok=True)
    if not missing:
        return None
    log.info("from the build, not from the system: %s", ", ".join(path.name for path in missing))
    used.mkdir(exist_ok=True)
    for path in missing:
        link = used / path.name
        if not link.exists():
            link.unlink(missing_ok=True)  # a link to a folder that is gone
            link.symlink_to(path)
    return used


def child_environments() -> tuple[dict[str, str] | None, dict[str, str] | None]:
    """The environments of the Python children and of Godot, None is the same as here.

    PyInstaller puts its folder in front of the system libraries. The Python children need that,
    but in Godot these copies could break the driver of the graphics card.
    """
    folder = bundle.bundle_dir()
    if folder is None or sys.platform != "linux":
        return None, None
    used = use_missing(folder)
    original = os.environ.get(f"{PATH}_ORIG", "")
    return (
        _with_path(os.environ.get(PATH, ""), used),
        _with_path(original, used),
    )


def _with_path(path: str, extra: Path | None) -> dict[str, str]:
    environment = dict(os.environ)
    folders = [folder for folder in (path, str(extra or "")) if folder]
    environment.pop(PATH, None)
    if folders:
        environment[PATH] = os.pathsep.join(folders)
    return environment
