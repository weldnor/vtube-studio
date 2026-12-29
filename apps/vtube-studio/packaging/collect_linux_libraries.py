"""Copies the system libraries that a Linux desktop may lack into a folder of the single-file build.

They are a reserve: the launcher uses only those that the computer does not have, see
vtube_launcher/libraries.py. Usage: collect_linux_libraries.py <folder>
"""

from __future__ import annotations

import re
import shutil
import subprocess
import sys
from pathlib import Path

from vtube_launcher.libraries import system_libraries

NEEDED = (
    # MediaPipe and OpenCV
    "libEGL.so.1",
    "libGL.so.1",
    "libGLESv2.so.2",
    "libICE.so.6",
    "libSM.so.6",
    "libX11.so.6",
    "libXext.so.6",
    "libglib-2.0.so.0",
    "libgthread-2.0.so.0",
    "libxcb.so.1",
    # Godot loads these when it starts
    "libXcursor.so.1",
    "libXi.so.6",
    "libXinerama.so.1",
    "libXrandr.so.2",
    "libXrender.so.1",
    "libasound.so.2",
    "libdbus-1.so.3",
    "libfontconfig.so.1",
    "libpulse.so.0",
    "libudev.so.1",
    "libvulkan.so.1",
    "libwayland-client.so.0",
    "libwayland-cursor.so.0",
    "libwayland-egl.so.1",
    "libxkbcommon.so.0",
)
# Parts of glibc and of the compiler: every system has them, and a copy must not replace them.
SYSTEM = re.compile(
    r"(ld-linux.*|lib(c|m|dl|rt|pthread|resolv|util|nsl|anl|mvec|gcc_s|stdc\+\+))\.so\..*"
)


def dependencies(library: Path) -> dict[str, Path]:
    output = subprocess.run(["ldd", str(library)], check=True, capture_output=True, text=True)
    found = re.findall(r"^\s*(\S+) => (/\S+)", output.stdout, re.MULTILINE)
    return {name: Path(path) for name, path in found}


def main() -> int:
    target = Path(sys.argv[1])
    target.mkdir(parents=True, exist_ok=True)
    available = system_libraries()
    if missing := [name for name in NEEDED if name not in available]:
        print(f"install the packages with these libraries first: {', '.join(missing)}")
        return 1
    libraries = {name: available[name] for name in NEEDED}
    for path in list(libraries.values()):
        libraries |= dependencies(path)
    for name, path in libraries.items():
        if not SYSTEM.fullmatch(name):
            shutil.copy(path, target / name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
