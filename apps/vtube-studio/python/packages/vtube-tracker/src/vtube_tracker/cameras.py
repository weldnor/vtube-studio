"""Camera listing and opening with the native OpenCV backend of each OS."""

from __future__ import annotations

import logging
import sys
from dataclasses import dataclass
from typing import Any

import cv2
import numpy as np
import numpy.typing as npt
from cv2_enumerate_cameras import enumerate_cameras

log = logging.getLogger("vtube.tracker")

Frame = npt.NDArray[np.uint8]

BACKENDS = {
    # DirectShow is slower to open and halves the frame rate in low light on some cameras.
    "win32": [cv2.CAP_MSMF, cv2.CAP_DSHOW],
    "darwin": [cv2.CAP_AVFOUNDATION],
    "linux": [cv2.CAP_V4L2],
}
COMMON_MODES = [(640, 480), (1280, 720), (1920, 1080), (2560, 1440), (3840, 2160)]
# Our own output: v4l2loopback is created with this label, OBS is used elsewhere.
OWN_CAMERAS = ("vtube-studio", "obs virtual camera")


class CameraError(RuntimeError):
    """The camera cannot be opened; the text is shown to the user."""


@dataclass(frozen=True, slots=True)
class CameraInfo:
    index: int
    name: str


@dataclass(frozen=True, slots=True)
class CameraRequest:
    device: int | str = 0
    width: int = 1280
    height: int = 720
    fps: float = 30.0


def backends() -> list[int]:
    return BACKENDS.get(sys.platform, [cv2.CAP_ANY])


def is_own_camera(name: str) -> bool:
    return any(own in name.lower() for own in OWN_CAMERAS)


def list_cameras() -> list[CameraInfo]:
    """Cameras of the preferred backend, without our own virtual camera."""
    found = [CameraInfo(int(c.index), str(c.name)) for c in enumerate_cameras(backends()[0])]
    return [camera for camera in found if not is_own_camera(camera.name)]


def probe_modes(index: int) -> list[tuple[int, int]]:
    """Resolutions the camera accepts, found by trying the common ones."""
    capture = cv2.VideoCapture(index, backends()[0])
    modes: list[tuple[int, int]] = []
    try:
        if not capture.isOpened():
            return []
        for width, height in COMMON_MODES:
            capture.set(cv2.CAP_PROP_FRAME_WIDTH, width)
            capture.set(cv2.CAP_PROP_FRAME_HEIGHT, height)
            actual = (
                int(capture.get(cv2.CAP_PROP_FRAME_WIDTH)),
                int(capture.get(cv2.CAP_PROP_FRAME_HEIGHT)),
            )
            if actual not in modes and min(actual) > 0:
                modes.append(actual)
    finally:
        capture.release()
    return modes


def find_camera(device: int | str, cameras: list[CameraInfo]) -> CameraInfo:
    """Resolve an index or a (part of a) name to a camera."""
    if isinstance(device, str) and device.strip().isdigit():
        device = int(device)
    if isinstance(device, int):
        for camera in cameras:
            if camera.index == device:
                return camera
    else:
        wanted = device.lower()
        exact = [c for c in cameras if c.name.lower() == wanted]
        for camera in exact or [c for c in cameras if wanted and wanted in c.name.lower()]:
            return camera
    known = ", ".join(f"{c.index}: {c.name}" for c in cameras) or "none"
    raise CameraError(f"Camera {device!r} was not found. Available cameras: {known}.")


def _open_help(name: str) -> str:
    text = f"Cannot open camera '{name}'. It may be used by another application."
    if sys.platform == "darwin":
        text += (
            " Check that camera access is allowed in System Settings > Privacy & Security > Camera."
        )
    elif sys.platform == "win32":
        text += " Check that camera access is allowed in Settings > Privacy & security > Camera."
    else:
        text += " Check that your user may read the device (group 'video')."
    return text


class Camera:
    """An opened camera, or a looping video file for tests."""

    def __init__(self, capture: Any, name: str, *, is_file: bool) -> None:
        self._capture = capture
        self.name = name
        self.is_file = is_file
        self.width = int(capture.get(cv2.CAP_PROP_FRAME_WIDTH))
        self.height = int(capture.get(cv2.CAP_PROP_FRAME_HEIGHT))
        self.fps = float(capture.get(cv2.CAP_PROP_FPS))

    def read(self) -> Frame | None:
        """The next frame as BGR, or None when the camera is gone."""
        ok, frame = self._capture.read()
        if not ok and self.is_file:
            self._capture.set(cv2.CAP_PROP_POS_FRAMES, 0)
            ok, frame = self._capture.read()
        return frame if ok else None

    def close(self) -> None:
        self._capture.release()


def open_video(path: str) -> Camera:
    capture = cv2.VideoCapture(path)
    if not capture.isOpened():
        raise CameraError(f"Cannot open video file '{path}'.")
    return Camera(capture, path, is_file=True)


def open_camera(request: CameraRequest) -> Camera:
    info = find_camera(request.device, list_cameras())
    for backend in backends():
        index = info.index
        if backend != backends()[0]:
            # Backends number devices differently, so look the camera up by name.
            same = [c for c in enumerate_cameras(backend) if c.name == info.name]
            if not same:
                continue
            index = int(same[0].index)
        capture = cv2.VideoCapture(index, backend)
        if capture.isOpened():
            capture.set(cv2.CAP_PROP_FRAME_WIDTH, request.width)
            capture.set(cv2.CAP_PROP_FRAME_HEIGHT, request.height)
            capture.set(cv2.CAP_PROP_FPS, request.fps)
            # Uncompressed 720p does not fit USB 2.0 at 30 FPS. Goes last: DirectShow
            # falls back to an uncompressed format when the size or FPS is set after it.
            if sys.platform != "darwin":
                capture.set(cv2.CAP_PROP_FOURCC, cv2.VideoWriter.fourcc(*"MJPG"))
            capture.set(cv2.CAP_PROP_BUFFERSIZE, 1)
            # A busy camera may open and fail only on the first frame.
            if capture.read()[0]:
                camera = Camera(capture, info.name, is_file=False)
                log.info(
                    "camera '%s': %dx%d at %.0f FPS (requested %dx%d at %.0f)",
                    camera.name,
                    camera.width,
                    camera.height,
                    camera.fps,
                    request.width,
                    request.height,
                    request.fps,
                )
                return camera
        capture.release()
    raise CameraError(_open_help(info.name))
