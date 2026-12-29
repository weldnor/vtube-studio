import re
import subprocess
import sys
from pathlib import Path

import pytest
from vtube_launcher import __main__ as launcher
from vtube_launcher import version


def make_app(folder: Path) -> Path:
    (folder / "godot").mkdir()
    (folder / "godot" / "project.godot").write_text(
        'config_version=5\n\n[application]\n\nconfig/version="1.2.3"\n', encoding="utf-8"
    )
    return folder


def git(folder: Path, *arguments: str) -> None:
    identity = ["-c", "user.name=test", "-c", "user.email=test@localhost"]
    command = ["git", "-C", str(folder), *identity, "-c", "commit.gpgsign=false", *arguments]
    subprocess.run(command, check=True, capture_output=True)


def test_sources_have_a_version() -> None:
    assert re.match(r"\d+\.\d+\.\d+(\+|$)", version.app_version())


def test_version_names_the_commit(tmp_path: Path) -> None:
    app = make_app(tmp_path)
    git(app, "init")
    git(app, "add", ".")
    git(app, "commit", "-m", "first")
    git(app, "tag", "v1.2.3")
    clean = version.source_version(app)
    assert re.fullmatch(r"1\.2\.3\+[0-9a-f]{7,}", clean)
    with (app / "godot" / "project.godot").open("a", encoding="utf-8") as file:
        file.write("; changed\n")
    assert version.source_version(app) == clean + "-dirty"


def test_version_without_git(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    app = make_app(tmp_path)
    monkeypatch.setenv("PATH", "")
    assert version.source_version(app) == "1.2.3"


def test_single_file_build_carries_its_version(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    (tmp_path / version.VERSION_FILE).write_text("1.2.3+abcdef0\n", encoding="utf-8")
    monkeypatch.setattr(sys, "frozen", True, raising=False)
    monkeypatch.setattr(sys, "_MEIPASS", str(tmp_path), raising=False)
    monkeypatch.setattr(sys, "argv", ["vtube", "--version"])
    with pytest.raises(SystemExit) as done:
        launcher.main()
    assert done.value.code == 0
    assert capsys.readouterr().out.strip() == "vtube-studio 1.2.3+abcdef0"
