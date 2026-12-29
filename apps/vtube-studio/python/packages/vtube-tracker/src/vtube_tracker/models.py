"""MediaPipe model files: downloaded once, verified and cached."""

from __future__ import annotations

import hashlib
import logging
import os
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

log = logging.getLogger("vtube.tracker")

BASE_URL = "https://storage.googleapis.com/mediapipe-models"
SEGMENTER = (
    f"{BASE_URL}/image_segmenter/selfie_segmenter_landscape/float16/1/selfie_segmenter_landscape.tflite",
    "490e9ea734313e0de10fa0cd9e3c6133e36ea4db2b7a49bde9ef019f72796b8e",
)
# Apache 2.0, from the OpenCV model zoo. It runs in OpenCV, not in MediaPipe.
SEGMENTER_CHECK = (
    "https://huggingface.co/opencv/human_segmentation_pphumanseg/resolve/e876e63603f6c65c1a22576bfd5fc7c07ecf9eb9/human_segmentation_pphumanseg_2023mar.onnx",
    "552d8a984054e59b5d773d24b9b12022b22046ceb2bbc4c9aaeaceb36a9ddf24",
)
FACE_LANDMARKER = (
    f"{BASE_URL}/face_landmarker/face_landmarker/float16/1/face_landmarker.task",
    "64184e229b263107bc2b804c6625db1341ff2bb731874b0bcc2fe6544e0bc9ff",
)
GESTURE_RECOGNIZER = (
    f"{BASE_URL}/gesture_recognizer/gesture_recognizer/float16/1/gesture_recognizer.task",
    "97952348cf6a6a4915c2ea1496b4b37ebabc50cbbf80571435643c455f2b0482",
)

# Every model above; the single-file build packs them all, see scripts/build_binary.sh.
ALL = (SEGMENTER, SEGMENTER_CHECK, FACE_LANDMARKER, GESTURE_RECOGNIZER)

# Pauses before the next attempts: servers answer 503 when busy, networks drop for a moment.
RETRY_PAUSES_S = (1.0, 3.0)


class ModelError(RuntimeError):
    """A model file cannot be obtained; the text is shown to the user."""


def models_dir() -> Path:
    if override := os.environ.get("VTUBE_MODELS_DIR"):
        return Path(override)
    if sys.platform == "win32":
        base = Path(os.environ.get("LOCALAPPDATA", Path.home() / "AppData" / "Local"))
    elif sys.platform == "darwin":
        base = Path.home() / "Library" / "Caches"
    else:
        base = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache"))
    return base / "vtube-studio" / "models"


def fetch(model: tuple[str, str]) -> bytes:
    """Contents of the model file, downloading it on first use."""
    return fetch_path(model).read_bytes()


def bundled_models_dir() -> Path | None:
    """Models packed into the single-file build, see scripts/build_binary.sh."""
    folder = getattr(sys, "_MEIPASS", None)
    return Path(folder) / "models" if getattr(sys, "frozen", False) and folder else None


def fetch_path(model: tuple[str, str]) -> Path:
    """Cached file for a (URL, SHA-256) pair."""
    url, digest = model
    name = url.rsplit("/", 1)[1]
    if (bundled := bundled_models_dir()) and (bundled / name).is_file():
        return bundled / name
    path = models_dir() / name
    if path.is_file():
        if hashlib.sha256(path.read_bytes()).hexdigest() == digest:
            return path
        log.warning("model %s is damaged, downloading it again", path)
    data = _download(url)
    if hashlib.sha256(data).hexdigest() != digest:
        raise ModelError(f"Model {url} has an unexpected checksum.")
    path.parent.mkdir(parents=True, exist_ok=True)
    partial = path.with_name(f"{path.name}.{os.getpid()}.part")
    partial.write_bytes(data)
    try:
        partial.replace(path)
    except PermissionError:
        # On Windows another process may have just stored the same file and be reading it.
        partial.unlink()
        if not path.is_file():
            raise
    return path


def _download(url: str) -> bytes:
    for pause in (*RETRY_PAUSES_S, None):
        log.info("downloading %s", url)
        try:
            with urllib.request.urlopen(url, timeout=30) as response:
                data: bytes = response.read()
                return data
        except OSError as error:
            # A missing file or a refusal does not change on its own; "too many requests" does.
            lasting = (
                isinstance(error, urllib.error.HTTPError) and error.code < 500 and error.code != 429
            )
            if lasting or pause is None:
                raise ModelError(f"Cannot download model {url}: {error}") from error
            log.warning("cannot download %s (%s), trying again", url, error)
            time.sleep(pause)
    raise AssertionError("unreachable")
