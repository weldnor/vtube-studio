"""MCP server that edits the nodes and scenes of a running vtube-studio."""

from __future__ import annotations

import argparse
from typing import Any

from mcp.server.fastmcp import FastMCP

from .client import DEFAULT_PORT, call

INSTRUCTIONS = """\
Edits the project that is open in vtube-studio, a webcam application. The pipeline is a graph of
nodes from CameraSource to Output, whose picture goes to the preview and to the virtual camera; a
SceneRender node shows a scene of 3D objects, images and texts. Call get_project and list_types
first: they give ids, ports, parameters and their ranges. The picture may be on the air in a call: every change is visible at once. Every
command is one undo step. `errors` in an answer lists what is wrong with the project now; an error
on the way to Output freezes the picture. `warnings` lists files outside of the project folder: they
work here, but not on another computer. Files are never copied by these tools, the user does it with
"Copy to project" in the editor; prefer the paths in `project_files` of get_project. Nothing is written to the file until save_project,
call it only when the user asks to save."""


def _arguments(**values: Any) -> dict[str, Any]:
    """Without the arguments that were not given."""
    return {name: value for name, value in values.items() if value is not None}


def create_server(port: int) -> FastMCP:
    server = FastMCP("vtube-studio", instructions=INSTRUCTIONS)

    def run(method: str, **values: Any) -> dict[str, Any]:
        result: dict[str, Any] = call(port, method, _arguments(**values))
        return result

    @server.tool()
    def get_project() -> dict[str, Any]:
        """Nodes, links, scenes with their objects, errors and warnings of the open project.

        `project_files` are the files in its folder "assets", the paths fit the fields for files.
        """
        return run("get_project")

    @server.tool()
    def list_types() -> dict[str, Any]:
        """Types of nodes and scene objects with ports, parameters, ranges and built-in files.

        Also the channels of the face and the hands that objects can follow, and what starts events.
        """
        return run("list_types")

    @server.tool()
    def add_node(
        type: str,
        params: dict[str, Any] | None = None,
        links: list[dict[str, Any]] | None = None,
        position: list[float] | None = None,
    ) -> dict[str, Any]:
        """Add a processing node. Returns its id; connect it with connect_nodes.

        position is [x, y] on the canvas, by default to the right of the other nodes.
        Only sound nodes have links, which make parameters follow channels, see `links` in list_types.
        """
        return run("add_node", type=type, params=params, links=links, position=position)

    @server.tool()
    def set_node(
        node: str,
        params: dict[str, Any] | None = None,
        links: list[dict[str, Any]] | None = None,
        muted: bool | None = None,
    ) -> dict[str, Any]:
        """Change parameters of a node, or mute it: then video or sound goes through it unchanged.

        links replaces the whole list of links of a sound node, as in add_node.
        """
        return run("set_node", node=node, params=params, links=links, muted=muted)

    @server.tool()
    def remove_nodes(nodes: list[str], reconnect: bool = False) -> dict[str, Any]:
        """Remove nodes with their links. With reconnect, their neighbours are linked instead."""
        return run("remove_nodes", nodes=nodes, reconnect=reconnect)

    @server.tool()
    def connect_nodes(from_node: str, output: str, to_node: str, input: str) -> dict[str, Any]:
        """Link an output port to an input port. The old link of the input is replaced."""
        return run("connect", from_node=from_node, output=output, to_node=to_node, input=input)

    @server.tool()
    def disconnect_input(node: str, input: str) -> dict[str, Any]:
        """Remove the link that comes into an input port."""
        return run("disconnect", node=node, input=input)

    @server.tool()
    def add_scene(values: dict[str, Any] | None = None) -> dict[str, Any]:
        """Add a scene with a camera, the person and their head. Returns its id.

        To show it, set the parameter `scene` of a SceneRender node. Several nodes may show one scene, each
        through a camera of its own (`camera`), when their `video` and `mask` come from the same nodes.
        """
        return run("add_scene", values=values)

    @server.tool()
    def set_scene(scene: str, values: dict[str, Any]) -> dict[str, Any]:
        """Change fields of a scene: name, camera (id of a camera object), camera_time (seconds of
        the move to another camera, 0 jumps), background, ambient.

        `script` is the path of a Lua file, it starts to work at once.
        """
        return run("set_scene", scene=scene, values=values)

    @server.tool()
    def remove_scene(scene: str) -> dict[str, Any]:
        """Remove a scene that no node shows."""
        return run("remove_scene", scene=scene)

    @server.tool()
    def add_object(scene: str, type: str, values: dict[str, Any] | None = None) -> dict[str, Any]:
        """Add an object to a scene. Returns its id. A hat goes into the parent of type head."""
        return run("add_object", scene=scene, type=type, values=values)

    @server.tool()
    def set_object(scene: str, object: str, values: dict[str, Any]) -> dict[str, Any]:
        """Change fields of an object, for example position, visible or parent.

        With a new parent the object stays where it is, unless position is given too.
        `links` make fields follow the face or a hand of the user, see `links` and `channels` in list_types.
        """
        return run("set_object", scene=scene, object=object, values=values)

    @server.tool()
    def remove_object(scene: str, object: str) -> dict[str, Any]:
        """Remove an object with everything inside of it."""
        return run("remove_object", scene=scene, object=object)

    @server.tool()
    def undo() -> dict[str, Any]:
        """Undo the last step. The history is shared with the user, it may be their edit."""
        return run("undo")

    @server.tool()
    def redo() -> dict[str, Any]:
        """Do the last undone step again."""
        return run("redo")

    @server.tool()
    def save_project() -> dict[str, Any]:
        """Write the project to its file. Only when the user asks for it."""
        return run("save")

    return server


def main() -> None:
    parser = argparse.ArgumentParser(prog="vtube-mcp", description=__doc__)
    parser.add_argument(
        "--port", type=int, default=DEFAULT_PORT, help="port of vtube-studio (default: 7713)"
    )
    create_server(parser.parse_args().port).run()


if __name__ == "__main__":
    main()
