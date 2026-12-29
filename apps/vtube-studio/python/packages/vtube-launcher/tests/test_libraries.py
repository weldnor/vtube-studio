import sys
from pathlib import Path

import pytest
from vtube_launcher import libraries

linux_only = pytest.mark.skipif(sys.platform != "linux", reason="Linux libraries")


def test_sources_keep_the_environment() -> None:
    assert libraries.child_environments() == (None, None)


@linux_only
def test_only_missing_libraries_come_from_the_build(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    reserve = tmp_path / "libraries"
    reserve.mkdir()
    for name in ("libc.so.6", "libnothing.so.1"):
        (reserve / name).write_bytes(b"")
    monkeypatch.setattr(sys, "frozen", True, raising=False)
    monkeypatch.setattr(sys, "_MEIPASS", str(tmp_path), raising=False)
    monkeypatch.setenv("LD_LIBRARY_PATH", str(tmp_path))
    monkeypatch.delenv("LD_LIBRARY_PATH_ORIG", raising=False)
    python, godot = libraries.child_environments()
    used = tmp_path / "libraries-used"
    assert [path.name for path in used.iterdir()] == ["libnothing.so.1"]
    assert python is not None
    assert godot is not None
    assert python["LD_LIBRARY_PATH"] == f"{tmp_path}:{used}"
    assert godot["LD_LIBRARY_PATH"] == str(used)


@linux_only
def test_a_library_installed_later_replaces_the_one_of_the_build(tmp_path: Path) -> None:
    reserve = tmp_path / "libraries"
    reserve.mkdir()
    (reserve / "libc.so.6").write_bytes(b"")
    used = tmp_path / "libraries-used"
    used.mkdir()
    (used / "libc.so.6").symlink_to(reserve / "libc.so.6")  # it was missing at the last start
    assert libraries.use_missing(tmp_path) is None
    assert list(used.iterdir()) == []
