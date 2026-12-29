import hashlib
import io
import threading
import zipfile
from collections.abc import Iterator
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import pytest
from vtube_voice.files import MEANVC2, OPENVOICE, RUNTIMES, DownloadError, File, Stopped, Store

DATA = bytes(range(256)) * 4096  # 1 MB


class Web:
    """A server with one file. It can lie about it and drop the connection."""

    def __init__(self) -> None:
        self.data = DATA
        self.breaks_after: int | None = None
        self.ranges: list[str | None] = []
        web = self

        class Handler(BaseHTTPRequestHandler):
            def do_GET(self) -> None:
                wanted = self.headers.get("Range")
                web.ranges.append(wanted)
                start = int(wanted.removeprefix("bytes=").rstrip("-")) if wanted else 0
                body = web.data[start:]
                self.send_response(206 if wanted else 200)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body[: web.breaks_after])

            def log_message(self, *_: object) -> None:
                pass

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.url = f"http://127.0.0.1:{self.server.server_port}/model"
        threading.Thread(target=self.server.serve_forever, daemon=True).start()


@pytest.fixture
def web() -> Iterator[Web]:
    result = Web()
    yield result
    result.server.shutdown()
    result.server.server_close()


def file(web: Web, data: bytes = DATA, path: str = "some/model.onnx") -> File:
    return File(path, web.url, len(data), hashlib.sha256(data).hexdigest())


def fetch(store: Store, wanted: File) -> list[int]:
    told: list[int] = []
    store.fetch([wanted], told.append, lambda: False)
    return told


def test_a_good_file(web: Web, tmp_path: Path) -> None:
    store, wanted = Store(tmp_path), file(web)
    assert store.missing([wanted]) == [wanted]
    told = fetch(store, wanted)
    assert store.path(wanted).read_bytes() == DATA
    assert told == sorted(told) and told[-1] == len(DATA)
    assert store.missing([wanted]) == []
    fetch(store, wanted)
    assert len(web.ranges) == 1  # not again


def test_a_damaged_file_is_not_kept(web: Web, tmp_path: Path) -> None:
    store, wanted = Store(tmp_path), file(web)
    web.data = DATA[:-1] + b"?"
    with pytest.raises(DownloadError, match=r"model\.onnx is damaged"):
        fetch(store, wanted)
    assert [path for path in tmp_path.rglob("*") if path.is_file()] == []
    web.data = DATA
    fetch(store, wanted)
    assert store.missing([wanted]) == []


def test_an_interrupted_file_goes_on(web: Web, tmp_path: Path) -> None:
    store, wanted = Store(tmp_path), file(web)
    web.breaks_after = 600_000
    with pytest.raises(DownloadError, match="Cannot download"):
        fetch(store, wanted)
    assert store.missing([wanted]) == [wanted]
    web.breaks_after = None
    told = fetch(store, wanted)
    assert web.ranges == [None, "bytes=600000-"]
    assert told[0] > 600_000
    assert store.path(wanted).read_bytes() == DATA


def test_no_server(web: Web, tmp_path: Path) -> None:
    web.server.shutdown()
    web.server.server_close()
    with pytest.raises(DownloadError, match="Cannot download"):
        fetch(Store(tmp_path), file(web))


def test_stopping(web: Web, tmp_path: Path) -> None:
    store, wanted = Store(tmp_path), file(web)
    with pytest.raises(Stopped):
        store.fetch([wanted], lambda _: None, lambda: True)
    assert store.missing([wanted]) == [wanted]


def test_a_wheel_is_unpacked(web: Web, tmp_path: Path) -> None:
    memory = io.BytesIO()
    with zipfile.ZipFile(memory, "w") as archive:
        archive.writestr("package/__init__.py", "answer = 42")
    web.data = memory.getvalue()
    store = Store(tmp_path)
    wanted = file(web, web.data, "runtime/package-1.0-py3-none-any.whl")
    fetch(store, wanted)
    assert (store.path(wanted) / "package" / "__init__.py").read_text() == "answer = 42"
    assert store.missing([wanted]) == []


def test_every_file_is_pinned() -> None:
    for wanted in (*RUNTIMES.values(), *OPENVOICE, *MEANVC2):
        assert wanted.url.startswith("https://")
        assert "/main/" not in wanted.url
        assert len(wanted.sha256) == 64
        assert wanted.size > 0
