"""Installs the driver of the virtual camera. Runs only when the user asks for it.

A driver cannot be a part of the application: the system has to load it. On Windows and macOS it
comes with OBS Studio, on Linux it is a kernel module from the packages of the distribution.
"""

from __future__ import annotations

import hashlib
import logging
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path

from .environment import find_problem

log = logging.getLogger("vtube.output")

OBS_VERSION = "33.0.3"
OBS_URL = f"https://github.com/obsproject/obs-studio/releases/download/{OBS_VERSION}"
CHUNK = 1 << 18
# The installer registers the camera in the background and does not wait for it.
REGISTRATION_S = 20.0
SYSTEM_TIMEOUT_S = 900.0

Progress = Callable[[str], None]


class DriverError(RuntimeError):
    """The driver is not installed; the text is shown to the user."""


@dataclass(frozen=True, slots=True)
class Download:
    name: str
    sha256: str


OBS_WINDOWS = Download(
    f"OBS-Studio-{OBS_VERSION}-Windows-x64-Installer.exe",
    "700be33c01468c2a1e43820bbcc49ba914f570f0f82250022bb680fba43b2a67",
)
OBS_MACOS = Download(
    f"OBS-Studio-{OBS_VERSION}-macOS-Apple.dmg",
    "92212873b6f84c54285203cac3f846590ac00dfad76b312cf266100ff5edf0c8",
)

# Runs as root. Options that the user already has for the module stay as they are.
LINUX_SCRIPT = """
set -e
options='devices=1 video_nr=10 card_label=vtube-studio exclusive_caps=1'
if ! modinfo v4l2loopback >/dev/null 2>&1; then
    export DEBIAN_FRONTEND=noninteractive
    apt-get update
    apt-get install -y "linux-headers-$(uname -r)" v4l2loopback-dkms
fi
if ! grep -qs '^options v4l2loopback' /etc/modprobe.d/*.conf; then
    echo "options v4l2loopback $options" > /etc/modprobe.d/vtube-studio.conf
    echo v4l2loopback > /etc/modules-load.d/vtube-studio.conf
fi
if [ -e /sys/module/v4l2loopback ]; then modprobe -r v4l2loopback; fi
modprobe v4l2loopback $options
"""

MACOS_NEXT_STEP = """OBS Studio is installed and started. macOS asks for the last step:
  1. Allow the camera extension of OBS in System Settings.
  2. In OBS, press "Start Virtual Camera", then "Stop Virtual Camera", and close OBS.
  3. Press "Check again"."""


def installable(platform: str = sys.platform) -> str:
    """What `install` would install here, or an empty string when it cannot help."""
    if find_problem(platform) is None:
        return ""
    if platform in ("win32", "darwin"):
        return "OBS Studio"
    has_source = shutil.which("apt-get") or _has_module()
    if platform == "linux" and shutil.which("pkexec") and has_source:
        return "v4l2loopback"
    return ""


def _has_module() -> bool:
    """The module is installed, even if it is not loaded."""
    return bool(shutil.which("modinfo")) and _capture("modinfo", "v4l2loopback").returncode == 0


def install(progress: Progress) -> str:
    """Returns what is left for the user to do, usually nothing."""
    try:
        if sys.platform == "win32":
            _install_on_windows(progress)
        elif sys.platform == "darwin":
            _install_on_macos(progress)
            return MACOS_NEXT_STEP
        else:
            _install_on_linux(progress)
    except (OSError, subprocess.SubprocessError) as error:
        raise DriverError(f"Cannot install the virtual camera: {error}") from error
    if problem := find_problem():
        raise DriverError(problem)
    return ""


def fetch(download: Download, folder: Path, progress: Progress) -> Path:
    """Download the file and check that it is the expected one."""
    path = folder / download.name
    digest = hashlib.sha256()
    shown = -1
    with (
        urllib.request.urlopen(f"{OBS_URL}/{download.name}", timeout=30) as response,
        path.open("wb") as file,
    ):
        size = int(response.headers.get("Content-Length") or 0)
        done = 0
        while data := response.read(CHUNK):
            file.write(data)
            digest.update(data)
            done += len(data)
            percent = done * 100 // size if size else 0
            if percent != shown:
                shown = percent
                progress(f"Downloading OBS Studio {OBS_VERSION}: {percent}%")
    if digest.hexdigest() != download.sha256:
        raise DriverError("The downloaded OBS Studio has an unexpected checksum. Try again.")
    return path


def _install_on_windows(progress: Progress) -> None:
    with tempfile.TemporaryDirectory(prefix="vtube-driver-", ignore_cleanup_errors=True) as folder:
        installer = fetch(OBS_WINDOWS, Path(folder), progress)
        progress("Installing OBS Studio. Windows asks for permission.")
        code = _run_as_administrator(installer, "/S")
    if code == 5:
        raise DriverError("OBS Studio is running. Close it and try again.")
    if code != 0:
        raise DriverError(f"The installer of OBS Studio stopped with code {code}.")
    deadline = time.monotonic() + REGISTRATION_S
    while find_problem() and time.monotonic() < deadline:
        time.sleep(0.5)


def _run_as_administrator(program: Path, arguments: str) -> int:
    if sys.platform != "win32":
        raise OSError("only for Windows")
    import ctypes
    from ctypes import wintypes

    class ExecuteInfo(ctypes.Structure):
        _fields_ = (
            ("cbSize", wintypes.DWORD),
            ("fMask", ctypes.c_ulong),
            ("hwnd", wintypes.HWND),
            ("lpVerb", wintypes.LPCWSTR),
            ("lpFile", wintypes.LPCWSTR),
            ("lpParameters", wintypes.LPCWSTR),
            ("lpDirectory", wintypes.LPCWSTR),
            ("nShow", ctypes.c_int),
            ("hInstApp", wintypes.HINSTANCE),
            ("lpIDList", ctypes.c_void_p),
            ("lpClass", wintypes.LPCWSTR),
            ("hkeyClass", wintypes.HKEY),
            ("dwHotKey", wintypes.DWORD),
            ("hIcon", wintypes.HANDLE),
            ("hProcess", wintypes.HANDLE),
        )

    shell32 = ctypes.WinDLL("shell32", use_last_error=True)
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel32.WaitForSingleObject.argtypes = (wintypes.HANDLE, wintypes.DWORD)
    kernel32.GetExitCodeProcess.argtypes = (wintypes.HANDLE, ctypes.POINTER(wintypes.DWORD))
    kernel32.CloseHandle.argtypes = (wintypes.HANDLE,)
    info = ExecuteInfo(cbSize=ctypes.sizeof(ExecuteInfo))
    info.fMask = 0x40 | 0x100  # SEE_MASK_NOCLOSEPROCESS | SEE_MASK_NOASYNC
    info.lpVerb, info.lpFile, info.lpParameters = "runas", str(program), arguments
    if not shell32.ShellExecuteExW(ctypes.byref(info)):
        error = ctypes.get_last_error()
        if error == 1223:  # ERROR_CANCELLED
            raise DriverError("The installation was cancelled.")
        raise ctypes.WinError(error)
    try:
        if kernel32.WaitForSingleObject(info.hProcess, int(SYSTEM_TIMEOUT_S * 1000)) != 0:
            raise DriverError("The installer of OBS Studio did not finish in time.")
        code = wintypes.DWORD()
        kernel32.GetExitCodeProcess(info.hProcess, ctypes.byref(code))
        return int(code.value)
    finally:
        kernel32.CloseHandle(info.hProcess)


def _install_on_macos(progress: Progress) -> None:
    application = Path("/Applications/OBS.app")
    with tempfile.TemporaryDirectory(prefix="vtube-driver-", ignore_cleanup_errors=True) as folder:
        image = fetch(OBS_MACOS, Path(folder), progress)
        progress("Copying OBS Studio to Applications.")
        mounted = Path(folder) / "image"
        _run("hdiutil", "attach", "-nobrowse", "-readonly", "-mountpoint", str(mounted), str(image))
        try:
            _run("ditto", str(mounted / "OBS.app"), str(application))
        except DriverError:
            # Half a copy would look like an installed driver.
            shutil.rmtree(application, ignore_errors=True)
            raise
        finally:
            _run("hdiutil", "detach", "-force", str(mounted))
    _run("open", "-a", str(application), "--args", "--startvirtualcam")


def _install_on_linux(progress: Progress) -> None:
    progress("Installing v4l2loopback. The system asks for the password of an administrator.")
    result = _capture("pkexec", "/bin/sh", "-c", LINUX_SCRIPT)
    if result.returncode in (126, 127):
        raise DriverError("The installation was cancelled or not allowed.")
    if result.returncode != 0:
        log.error("%s%s", result.stdout, result.stderr)
        lines = result.stderr.strip().splitlines() or ["unknown error"]
        raise DriverError("Cannot install v4l2loopback:\n" + "\n".join(lines[-5:]))


def _run(*command: str) -> None:
    result = _capture(*command)
    if result.returncode != 0:
        raise DriverError(f"{command[0]}: {result.stderr.strip() or 'unknown error'}")


def _capture(*command: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        command, check=False, capture_output=True, text=True, timeout=SYSTEM_TIMEOUT_S
    )
