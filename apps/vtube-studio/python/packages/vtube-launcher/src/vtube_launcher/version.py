"""Version of the application: the number from godot/project.godot and the commit it is built from.

It looks like `0.1.0+a021223`, or `0.1.0+a021223-dirty` with uncommitted changes. The single-file
build has neither the sources nor git, so scripts/build_binary.sh writes the version into it.
"""

from __future__ import annotations

import re
import subprocess
from pathlib import Path

from . import bundle

VERSION_FILE = "version.txt"  # the same name in scripts/build_binary.sh and vtube-studio.spec


def app_version() -> str:
    if folder := bundle.bundle_dir():
        return (folder / VERSION_FILE).read_text(encoding="utf-8").strip()
    return source_version(Path(__file__).resolve().parents[5])


def source_version(app: Path) -> str:
    """The version of the sources in the application folder `app`."""
    number = version_number(app / "godot" / "project.godot")
    commit = _commit(app)
    return f"{number}+{commit}" if commit else number


def version_number(project_file: Path) -> str:
    text = project_file.read_text(encoding="utf-8")
    match = re.search(r'^config/version="([^"]+)"', text, re.MULTILINE)
    if match is None:
        raise ValueError(f"{project_file} has no config/version")
    return match[1]


def _commit(folder: Path) -> str:
    """Short hash of the current commit, or nothing without git, as in a downloaded archive."""
    command = ["git", "-C", str(folder), "describe", "--always", "--dirty", "--exclude", "*"]
    try:
        result = subprocess.run(command, check=False, capture_output=True, text=True, timeout=10)
    except (OSError, subprocess.TimeoutExpired):
        return ""
    return result.stdout.strip() if result.returncode == 0 else ""
