"""Sends commands to a running vtube-studio, see godot/control/control_server.gd."""

from __future__ import annotations

import json
import socket
from typing import Any

DEFAULT_PORT = 7713
TIMEOUT_S = 10.0


class AppError(Exception):
    """The application is not available or has refused the command."""


def call(port: int, method: str, params: dict[str, Any], timeout: float = TIMEOUT_S) -> Any:
    """Run one command. Every call has its own connection, so the application may be restarted."""
    request = json.dumps({"id": 1, "method": method, "params": params}) + "\n"
    try:
        with socket.create_connection(("127.0.0.1", port), timeout) as connection:
            connection.settimeout(timeout)
            connection.sendall(request.encode())
            with connection.makefile("rb") as stream:
                line = stream.readline()
    except TimeoutError as error:
        raise AppError("vtube-studio does not answer. The command may still be done.") from error
    except OSError as error:
        raise AppError(
            f"vtube-studio is not available on port {port}. Start it with `uv run vtube`, without --no-mcp."
        ) from error
    try:
        answer = json.loads(line)
    except ValueError as error:
        raise AppError("vtube-studio closed the connection without an answer.") from error
    if "error" in answer:
        raise AppError(str(answer["error"]))
    return answer["result"]
