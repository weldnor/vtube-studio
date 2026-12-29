import hashlib
import io
import urllib.error
from pathlib import Path
from typing import Any

import pytest
from vtube_tracker import models

DATA = b"model"
MODEL = ("https://example.com/files/model.task", hashlib.sha256(DATA).hexdigest())


@pytest.fixture
def answers(monkeypatch: pytest.MonkeyPatch, tmp_path: Path) -> list[Any]:
    """What the server answers, one item per request: bytes or an exception."""
    monkeypatch.setenv("VTUBE_MODELS_DIR", str(tmp_path))
    monkeypatch.setattr(models, "RETRY_PAUSES_S", (0.0, 0.0))
    queue: list[Any] = []

    def urlopen(url: str, timeout: float) -> io.BytesIO:
        answer = queue.pop(0)
        if isinstance(answer, Exception):
            raise answer
        return io.BytesIO(answer)

    monkeypatch.setattr(models.urllib.request, "urlopen", urlopen)
    return queue


def http_error(code: int) -> urllib.error.HTTPError:
    return urllib.error.HTTPError(MODEL[0], code, "error", {}, None)  # type: ignore[arg-type]


def test_busy_server_is_asked_again(answers: list[Any]) -> None:
    answers.extend([http_error(503), urllib.error.URLError("reset"), DATA])
    assert models.fetch(MODEL) == DATA
    assert not answers
    assert models.fetch(MODEL) == DATA  # from the cache, no request


def test_missing_file_is_not_asked_again(answers: list[Any]) -> None:
    answers.extend([http_error(404), DATA])
    with pytest.raises(models.ModelError, match="404"):
        models.fetch(MODEL)
    assert answers == [DATA]


def test_gives_up_after_the_last_attempt(answers: list[Any]) -> None:
    answers.extend([http_error(503), http_error(429), http_error(503)])
    with pytest.raises(models.ModelError, match="503"):
        models.fetch(MODEL)
    assert not answers


def test_single_file_build_uses_its_own_models(
    answers: list[Any], tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    bundle = tmp_path / "bundle"
    (bundle / "models").mkdir(parents=True)
    (bundle / "models" / "model.task").write_bytes(DATA)
    monkeypatch.setattr(models.sys, "frozen", True, raising=False)
    monkeypatch.setattr(models.sys, "_MEIPASS", str(bundle), raising=False)
    assert models.fetch(MODEL) == DATA
    assert not (tmp_path / "model.task").exists()
