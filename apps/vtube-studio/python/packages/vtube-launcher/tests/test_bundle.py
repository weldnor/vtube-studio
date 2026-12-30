import os
import sys
from pathlib import Path

import pytest
from vtube_launcher import bundle
from vtube_launcher.__main__ import find_godot


def test_sources_run_modules_with_python() -> None:
    assert bundle.python_command("vtube_tracker") == [sys.executable, "-m", "vtube_tracker"]
    assert bundle.bundle_dir() is None
    assert bundle.bundled_godot() is None


def test_packaged_build_runs_modules_with_itself(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(sys, "frozen", True, raising=False)
    monkeypatch.setattr(sys, "_MEIPASS", str(tmp_path), raising=False)
    assert bundle.python_command("vtube_output") == [sys.executable, "--run-module", "vtube_output"]
    assert bundle.bundle_dir() == tmp_path


@pytest.mark.parametrize(
    "name",
    ["vtube-studio.exe", "vtube-studio.x86_64", "vtube-studio.app/Contents/MacOS/vtube-studio"],
)
def test_bundled_godot_is_found_and_executable(tmp_path: Path, name: str) -> None:
    godot = tmp_path / "godot" / name
    godot.parent.mkdir(parents=True)
    godot.write_bytes(b"")
    godot.chmod(0o644)
    assert bundle.bundled_godot(tmp_path) == godot
    if sys.platform != "win32":
        assert os.access(godot, os.X_OK)


def test_run_module_passes_arguments_and_exit_code(
    monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    seen: list[list[str]] = []

    def fake_run(module: str, run_name: str, alter_sys: bool) -> None:
        seen.append([module, *sys.argv])
        raise SystemExit(3)

    monkeypatch.setattr(bundle.runpy, "run_module", fake_run)
    monkeypatch.setattr(sys, "argv", list(sys.argv))
    code = bundle.run_module(["vtube", "--run-module", "vtube_tracker", "--port", "7710"])
    assert code == 3
    assert seen == [["vtube_tracker", "vtube_tracker", "--port", "7710"]]


def test_run_module_refuses_other_modules(capsys: pytest.CaptureFixture[str]) -> None:
    assert bundle.run_module(["vtube", "--run-module", "os"]) == 2
    assert "usage" in capsys.readouterr().out


def test_the_build_contains_every_module() -> None:
    spec = Path(__file__).resolve().parents[4] / "packaging" / "vtube-studio.spec"
    text = spec.read_text(encoding="utf-8")
    for module in bundle.MODULES:
        assert f'"{module}.__main__"' in text, module
        assert f'"{module}"' in text, module


def test_the_windows_installer_waits_for_the_mutex_of_the_application() -> None:
    script = Path(__file__).resolve().parents[4] / "packaging" / "windows" / "vtube-studio.iss"
    assert f"AppMutex={bundle.MUTEX}\n" in script.read_text(encoding="utf-8")


def test_bundled_godot_goes_before_the_variable(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setenv("GODOT", sys.executable)
    assert find_godot(None) == sys.executable
    monkeypatch.setattr(bundle, "bundled_godot", lambda: tmp_path / "vtube-studio.exe")
    assert find_godot(None) == str(tmp_path / "vtube-studio.exe")
    assert find_godot(sys.executable) == sys.executable
