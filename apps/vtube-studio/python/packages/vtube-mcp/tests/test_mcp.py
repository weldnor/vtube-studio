"""The MCP server against a fake application."""

from __future__ import annotations

import asyncio
import json
import re
import socket
import sys
import threading
from collections.abc import Iterator
from pathlib import Path
from typing import Any

import pytest
from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client
from vtube_mcp.__main__ import create_server
from vtube_mcp.client import AppError, call

COMMANDS = Path(__file__).resolve().parents[4] / "godot" / "control" / "control_commands.gd"


class App:
    """Answers every connection with the same text and remembers the requests."""

    def __init__(self) -> None:
        self.requests: list[dict[str, Any]] = []
        self.answer = b'{"id": 1, "result": {"errors": []}}\n'
        self.server = socket.create_server(("127.0.0.1", 0))
        self.port: int = self.server.getsockname()[1]
        threading.Thread(target=self._serve, daemon=True).start()

    def _serve(self) -> None:
        while True:
            try:
                connection, _ = self.server.accept()
            except OSError:
                return
            with connection, connection.makefile("rb") as stream:
                self.requests.append(json.loads(stream.readline()))
                connection.sendall(self.answer)


@pytest.fixture
def app() -> Iterator[App]:
    fake = App()
    yield fake
    fake.server.close()


def test_errors(app: App) -> None:
    app.answer = b'{"id": 1, "error": "there is no node"}\n'
    with pytest.raises(AppError, match="there is no node"):
        call(app.port, "set_node", {})
    app.answer = b""
    with pytest.raises(AppError, match="without an answer"):
        call(app.port, "undo", {})
    with socket.create_server(("127.0.0.1", 0)) as unused:
        port = unused.getsockname()[1]
    with pytest.raises(AppError, match="uv run vtube"):
        call(port, "undo", {})


def test_tools_fit_the_commands_of_the_application(app: App) -> None:
    """Every tool sends a method and arguments that the application knows, and all are covered."""
    block = COMMANDS.read_text(encoding="utf-8").split("const METHODS")[1].split("\n}")[0]
    methods = {
        name: dict(re.findall(r'"(\w+)": "(\w+\??)"', arguments))
        for name, arguments in re.findall(r'\n\t"(\w+)": \{(.*)\}', block)
    }
    samples: dict[str, Any] = {"string": "x", "boolean": True, "array": [], "object": {}}

    async def run() -> None:
        server = create_server(app.port)
        for tool in await server.list_tools():
            arguments = {}
            for name, schema in tool.inputSchema["properties"].items():
                kind = schema.get("type") or schema["anyOf"][0]["type"]
                arguments[name] = samples[kind]
            await server.call_tool(tool.name, arguments)

    asyncio.run(run())
    sent = {request["method"]: set(request["params"]) for request in app.requests}
    assert sent == {name: set(arguments) for name, arguments in methods.items()}


def test_over_stdio(app: App) -> None:
    async def run() -> None:
        parameters = StdioServerParameters(
            command=sys.executable, args=["-m", "vtube_mcp", "--port", str(app.port)]
        )
        async with stdio_client(parameters) as streams, ClientSession(*streams) as session:
            await session.initialize()
            result = await session.call_tool("add_node", {"type": "Blend"})
            assert not result.isError
            app.answer = b'{"id": 1, "error": "no project is open"}\n'
            result = await session.call_tool("get_project", {})
            assert result.isError
            assert "no project is open" in str(result.content)

    asyncio.run(asyncio.wait_for(run(), 60))
    assert app.requests[0]["params"] == {"type": "Blend"}
