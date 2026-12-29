"""Settings of the application on this computer, shared with Godot (godot/common/app_settings.gd).

The launcher reads only what it needs before the processes start: the ports and MCP.
Godot reads and writes the whole file.
"""

from __future__ import annotations

import json
import logging
import os
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Any

log = logging.getLogger("vtube.launcher")

FILE_NAME = "settings.json"
MIN_PORT = 1024
MAX_PORT = 65535


@dataclass(frozen=True, slots=True)
class LaunchSettings:
    tracker_port: int = 7710
    output_port: int = 7711
    mcp: bool = True
    mcp_port: int = 7713


DEFAULTS = LaunchSettings()


def settings_dir() -> Path:
    """The folder where the operating system keeps settings of applications."""
    if override := os.environ.get("VTUBE_SETTINGS_DIR"):
        return Path(override)
    if sys.platform == "win32":
        base = Path(os.environ.get("APPDATA", Path.home() / "AppData" / "Roaming"))
    elif sys.platform == "darwin":
        base = Path.home() / "Library" / "Application Support"
    else:
        base = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config"))
    return base / "vtube-studio"


def settings_path() -> Path:
    return settings_dir() / FILE_NAME


def read(path: Path) -> dict[str, Any]:
    """The whole file, or an empty dictionary when it is missing or damaged."""
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return {}
    except (OSError, ValueError) as error:
        log.warning("cannot read the settings '%s', using the defaults: %s", path, error)
        return {}
    if not isinstance(data, dict):
        log.warning("the settings '%s' are not a JSON object, using the defaults", path)
        return {}
    return data


def _port(data: dict[str, Any], key: str, default: int) -> int:
    value = data.get(key, default)
    if isinstance(value, float) and value.is_integer():
        value = int(value)
    if isinstance(value, bool) or not isinstance(value, int) or not MIN_PORT <= value <= MAX_PORT:
        log.warning("setting '%s' must be a port from %d to %d", key, MIN_PORT, MAX_PORT)
        return default
    return value


def launch_settings(data: dict[str, Any]) -> LaunchSettings:
    """Bad values fall back to the defaults one by one."""
    mcp = data.get("mcp", DEFAULTS.mcp)
    if not isinstance(mcp, bool):
        log.warning("setting 'mcp' must be true or false")
        mcp = DEFAULTS.mcp
    result = LaunchSettings(
        tracker_port=_port(data, "tracker_port", DEFAULTS.tracker_port),
        output_port=_port(data, "output_port", DEFAULTS.output_port),
        mcp=mcp,
        mcp_port=_port(data, "mcp_port", DEFAULTS.mcp_port),
    )
    ports = [result.tracker_port, result.output_port, result.mcp_port]
    if len(set(ports)) < len(ports):
        log.warning("the ports in the settings must differ, using the default ports")
        return LaunchSettings(mcp=result.mcp)
    return result


def resolve(
    settings: LaunchSettings,
    *,
    tracker_port: int | None = None,
    output_port: int | None = None,
    mcp: bool | None = None,
    mcp_port: int | None = None,
) -> LaunchSettings:
    """Options of the command win over the file."""
    return LaunchSettings(
        tracker_port=settings.tracker_port if tracker_port is None else tracker_port,
        output_port=settings.output_port if output_port is None else output_port,
        mcp=settings.mcp if mcp is None else mcp,
        mcp_port=settings.mcp_port if mcp_port is None else mcp_port,
    )
