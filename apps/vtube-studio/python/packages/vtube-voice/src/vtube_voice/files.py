"""The runtime and the models: downloaded after the user agrees, verified, kept on this computer."""

from __future__ import annotations

import hashlib
import http.client
import logging
import os
import platform
import shutil
import sys
import urllib.error
import urllib.request
import zipfile
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from pathlib import Path

log = logging.getLogger("vtube.voice")

BLOCK = 1 << 18
TIMEOUT_S = 30


class DownloadError(RuntimeError):
    """The text is shown to the user."""


class Stopped(Exception):
    """Nobody needs the files any more."""


@dataclass(frozen=True, slots=True)
class File:
    path: str  # inside of the data folder
    url: str
    size: int
    sha256: str

    @property
    def is_wheel(self) -> bool:
        return self.path.endswith(".whl")


_PYPI = "https://files.pythonhosted.org/packages"
_OPENVOICE = (
    "https://huggingface.co/moonbox-dev/OpenVoiceV2-ONNX/resolve/"
    "1be2e319a10a88ff2d268eb1ec2977740df729f2/fp16"
)
_MEANVC2 = (
    "https://huggingface.co/kiarina/MeanVC2-ONNX/resolve/2db97430c6e315a819daa30e255e14615205a3d1"
)

# ONNX Runtime for a system that was measured, see design.md of the change add-voice-replacement.
# The one for Windows runs on the GPU through DirectML and on the processor.
RUNTIMES: dict[tuple[str, str], File] = {
    ("win32", "AMD64"): File(
        "runtime/onnxruntime_directml-1.24.4-cp312-cp312-win_amd64.whl",
        f"{_PYPI}/88/ea/33814eb0ec96775eda4c1d30b0d86e91d7d2cd0d84c66d3915aef0e06fa3/"
        "onnxruntime_directml-1.24.4-cp312-cp312-win_amd64.whl",
        25_111_930,
        "f2ecb68b7b7b259d2ef3112ae760149f9b5a1e7c0fbb73d539da6250a648a614",
    ),
    ("linux", "x86_64"): File(
        "runtime/onnxruntime-1.24.4-cp312-cp312-manylinux_2_28_x86_64.whl",
        f"{_PYPI}/6d/ab/5b68110e0460d73fad814d5bd11c7b1ddcce5c37b10177eb264d6a36e331/"
        "onnxruntime-1.24.4-cp312-cp312-manylinux_2_27_x86_64.manylinux_2_28_x86_64.whl",
        17_244_912,
        "0d640eb9f3782689b55cfa715094474cd5662f2f137be6a6f847a594b6e9705c",
    ),
}
OPENVOICE = (
    File(
        "openvoice-v2/converter.onnx",
        f"{_OPENVOICE}/converter.onnx",
        64_313_099,
        "22a79ab872d1fd3b9da5853f7725b97fddac1a6eee18f8478ea5d010973fa4c3",
    ),
    File(
        "openvoice-v2/ref_encoder.onnx",
        f"{_OPENVOICE}/ref_encoder.onnx",
        1_635_922,
        "50742432520f98aabe70148674109fbe66a33f3a73fa5cd014edd600830b6321",
    ),
)
MEANVC2 = tuple(
    File(f"meanvc2/{name.rsplit('/', 1)[-1]}", f"{_MEANVC2}/{name}", size, digest)
    for name, size, digest in (
        (
            "fbank.onnx",
            908_339,
            "ecbe193170abe98a8c0ba9299e8fe21b418145aca924e351c667b9257c3e28c8",
        ),
        (
            "asr.int8.onnx",
            28_655_587,
            "553869e3159af4497582072e66f09c16032a3b98ac2bad5c195b7443627616be",
        ),
        (
            "gtm.onnx",
            17_441_893,
            "f03ff1e9da3c373445f7518fa36fc99980fe4326447235fa89ea1923f57ee224",
        ),
        (
            "dit.int8.onnx",
            13_849_138,
            "52ac682ed1790b196333d1dbf99fa2806b6c52076c85e438c9dede968572675a",
        ),
        (
            "vocos.int8.onnx",
            12_998_461,
            "a0dbd4c83708f6e787ceebf1c1b0833398dbdea6af770887d27b19119bba2e16",
        ),
        (
            "speaker/speaker.int8.onnx",
            387_106_790,
            "ccd31b45eb2162937b94921d6e64fdd2cf5bf77193ad6f738e85f06a914a95ca",
        ),
    )
)

DPDFNET = File(
    "dpdfnet/dpdfnet2_48khz_hr.onnx",
    "https://huggingface.co/Ceva-IP/DPDFNet/resolve/"
    "dd6818d00f50c836fed43a6243ebe49116de5964/onnx/dpdfnet2_48khz_hr.onnx",
    10_493_337,
    "7f0575a5cec0ba4ffd8f8bd657e06d007e4ccdd955d76faab922b9d3291dc14b",
)


def runtime_file() -> File | None:
    """ONNX Runtime for this computer, or None when the voice changer is not offered here."""
    return RUNTIMES.get((sys.platform, platform.machine()))


def data_dir() -> Path:
    if override := os.environ.get("VTUBE_VOICE_DIR"):
        return Path(override)
    if sys.platform == "win32":
        base = Path(os.environ.get("LOCALAPPDATA", Path.home() / "AppData" / "Local"))
    elif sys.platform == "darwin":
        base = Path.home() / "Library" / "Application Support"
    else:
        base = Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local" / "share"))
    return base / "vtube-studio" / "voice"


class Store:
    """The files in one folder. Whatever has its final name there was verified. Two processes may fill
    it at the same time: each has a role, and its unfinished files have the role in their names."""

    def __init__(self, folder: Path, role: str = "") -> None:
        self.folder = folder
        self._unfinished = f".{role}" if role else ""

    def path(self, file: File) -> Path:
        """The file itself, or the folder that a wheel is unpacked to."""
        path = self.folder / file.path
        return path.with_suffix("") if file.is_wheel else path

    def missing(self, files: Sequence[File]) -> list[File]:
        return [file for file in files if not self._is_here(file)]

    def fetch(
        self,
        files: Sequence[File],
        progress: Callable[[int], None],
        is_stopped: Callable[[], bool],
    ) -> None:
        """Downloads what is missing. `progress` gets the bytes that are here already."""
        done = 0
        for file in self.missing(files):
            if self._is_here(file):  # the other process was faster
                done += file.size
                progress(done)
                continue
            self._fetch(file, lambda count, before=done: progress(before + count), is_stopped)  # type: ignore[misc]
            done += file.size

    def _is_here(self, file: File) -> bool:
        path = self.path(file)
        if file.is_wheel:
            return path.is_dir()
        return path.is_file() and path.stat().st_size == file.size

    def _fetch(
        self, file: File, progress: Callable[[int], None], is_stopped: Callable[[], bool]
    ) -> None:
        name = file.path.rsplit("/", 1)[-1]
        target = self.folder / file.path
        part = target.with_name(f"{target.name}{self._unfinished}.part")
        try:
            target.parent.mkdir(parents=True, exist_ok=True)
            self._download(file, part, progress, is_stopped)
            with part.open("rb") as stream:
                digest = hashlib.file_digest(stream, "sha256").hexdigest()
            if digest != file.sha256:
                part.unlink()
                raise DownloadError(f"The downloaded file {name} is damaged.")
            if file.is_wheel:
                self._unpack(file, part)
                part.unlink()
            else:
                self._finish(file, part)
        except (OSError, http.client.HTTPException, zipfile.BadZipFile) as error:
            reason = error.reason if isinstance(error, urllib.error.URLError) else error
            raise DownloadError(f"Cannot download {name}: {reason}") from error
        log.info("downloaded %s", name)

    @staticmethod
    def _download(
        file: File, part: Path, progress: Callable[[int], None], is_stopped: Callable[[], bool]
    ) -> None:
        """What an interrupted download left is continued."""
        have = part.stat().st_size if part.is_file() else 0
        if have >= file.size:
            part.unlink()  # not renamed, so it is not good
            have = 0
        request = urllib.request.Request(file.url, headers={"User-Agent": "vtube-studio"})
        if have:
            request.add_header("Range", f"bytes={have}-")
        log.info("downloading %s", file.url)
        with urllib.request.urlopen(request, timeout=TIMEOUT_S) as response:
            if have and response.status != 206:
                have = 0
            with part.open("ab" if have else "wb") as stream:
                while block := response.read(BLOCK):
                    if is_stopped():
                        raise Stopped
                    stream.write(block)
                    have += len(block)
                    progress(min(have, file.size))
                    if have > file.size:
                        break  # not our file, the checksum tells it
        if have < file.size:
            raise OSError("the connection was interrupted")

    def _finish(self, file: File, ready: Path) -> None:
        """Gives a verified file or folder its final name, unless the other process has done it."""
        try:
            if not self._is_here(file):
                ready.replace(self.path(file))
                return
        except OSError:
            if not self._is_here(file):
                raise
        if ready.is_dir():
            shutil.rmtree(ready, ignore_errors=True)
        else:
            ready.unlink()

    def _unpack(self, file: File, wheel: Path) -> None:
        folder = self.path(file)
        temporary = folder.with_name(f"{folder.name}{self._unfinished}.unpacking")
        shutil.rmtree(temporary, ignore_errors=True)
        with zipfile.ZipFile(wheel) as archive:
            archive.extractall(temporary)
        self._finish(file, temporary)
