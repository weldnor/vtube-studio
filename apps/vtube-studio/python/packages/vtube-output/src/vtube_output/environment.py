"""Checks of the virtual camera driver and setup instructions for each OS."""

from __future__ import annotations

import sys
from pathlib import Path

OBS_CAMERA_CLSID = "{A3FCE0F5-3493-419F-958A-ABA1250EC20B}"

INSTRUCTIONS = {
    "win32": """The OBS Virtual Camera is not available. To set it up:
  1. Install OBS Studio 28 or newer from https://obsproject.com/
  2. Start OBS once, press "Start Virtual Camera", then "Stop Virtual Camera".
  3. Close OBS and try again.""",
    "darwin": """The OBS Virtual Camera is not available. To set it up:
  1. Install OBS Studio 30 or newer from https://obsproject.com/
  2. Start OBS once, press "Start Virtual Camera" and allow the system extension
     when macOS asks for it, then press "Stop Virtual Camera".
  3. Close OBS and try again.""",
    "linux": """No v4l2loopback device is available. To set it up:
  1. Install the kernel module, for example: sudo apt install v4l2loopback-dkms
  2. Load it on the host (not in a container):
     sudo modprobe v4l2loopback devices=1 video_nr=10 card_label="vtube-studio" exclusive_caps=1
  3. Try again. Chrome sees the camera only with exclusive_caps=1.""",
}


def instructions(platform: str = sys.platform) -> str:
    return INSTRUCTIONS.get(platform, f"Virtual cameras are not supported on {platform}.")


def _windows_problem() -> bool:
    if sys.platform != "win32":
        return False
    import winreg

    try:
        winreg.CloseKey(winreg.OpenKey(winreg.HKEY_CLASSES_ROOT, f"CLSID\\{OBS_CAMERA_CLSID}"))
    except OSError:
        return True
    return False


def _macos_problem() -> bool:
    applications = (Path("/Applications"), Path.home() / "Applications")
    return not any((folder / "OBS.app").exists() for folder in applications)


def find_problem(platform: str = sys.platform, root: Path = Path("/")) -> str | None:
    """Instructions when the driver is missing, otherwise None."""
    if platform == "win32":
        return instructions(platform) if _windows_problem() else None
    if platform == "darwin":
        return instructions(platform) if _macos_problem() else None
    module = root / "sys" / "module" / "v4l2loopback"
    if not module.exists():
        return instructions(platform)
    caps = module / "parameters" / "exclusive_caps"
    if caps.exists() and not caps.read_text().strip().startswith(("Y", "1")):
        return (
            "v4l2loopback is loaded without exclusive_caps=1, so Chrome will not see the camera."
            " Reload it:\n  sudo modprobe -r v4l2loopback\n"
            "  sudo modprobe v4l2loopback devices=1 video_nr=10"
            ' card_label="vtube-studio" exclusive_caps=1'
        )
    return None
