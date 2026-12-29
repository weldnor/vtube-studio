# Control through MCP

Claude Code and other MCP clients can edit the open project: nodes, links, scenes and objects.

1. Start the application as usual (`uv run vtube`) and open a project.
2. Start `claude` in the root of the repository and allow the `vtube-studio` server from `.mcp.json`. `/mcp` shows its state.
3. Ask, for example: "Blur the background more and put the Christmas tree on my right".

Edits are visible in the picture at once, also during a call. Every command is one `Ctrl+Z` step, the file changes only when it is saved.
The assistant cannot start outputs or see the camera picture.
The port (7713, can be changed in the settings or with the `--mcp-port` flag; then add the arguments `--port <number>` to `.mcp.json`) is open only to this computer, but without a password:
while the application is running, any program on the computer can change the project, including assigning scripts. With the `--no-mcp` flag, or with "Let AI assistants edit the project" turned off in the settings, the port is not opened.
