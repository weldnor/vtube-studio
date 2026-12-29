# Development

```bash
cd apps/vtube-studio/python
uv sync --group dev
uv run --group dev pytest
uv run vtube-tracker --list-cameras
```

## Version

The version looks like `0.1.0+a021223`: the number and the commit that the application was started or built from. `-dirty` at the end means
that the code had uncommitted changes. `uv run vtube --version`, the first line of the log, the start screen
and the "Settings" window show it; include it in bug reports.

The number is stored in one place, `config/version` in `apps/vtube-studio/godot/project.godot`. For a new version:

1. change the number and commit it;
2. add a tag with the same number: `git tag v0.2.0 && git push origin v0.2.0`. "Release build" builds the files for the three systems
   and publishes them as a GitHub release. It stops with an error if the tag and the number differ.

`version` in the `pyproject.toml` files is the version of the internal packages, it does not affect the version of the application.
