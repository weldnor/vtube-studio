"""Where the frames of an output go."""

from __future__ import annotations

import logging
from dataclasses import dataclass, field
from typing import Any, Protocol

import numpy as np
import numpy.typing as npt

from .driver import installable
from .environment import find_problem, instructions

log = logging.getLogger("vtube.output")

HOST = "127.0.0.1"
Frame = npt.NDArray[np.uint8]


class OutputError(RuntimeError):
    """The output cannot be opened; the text is shown to the user."""

    def __init__(self, text: str, installable: str = "") -> None:
        super().__init__(text)
        self.installable = installable  # what the application can install to repair it


class Sink(Protocol):
    name: str

    @property
    def is_watched(self) -> bool:
        """Whether anybody sees the picture. Godot sends no frames to an output nobody watches."""
        ...

    def send(self, frame: Frame) -> None: ...

    def close(self) -> None: ...


@dataclass(frozen=True, slots=True)
class Mode:
    width: int
    height: int
    fps: float
    # Name or path of the virtual camera, empty for the first one that pyvirtualcam finds.
    device: str = ""
    # The frames are RGBA with colors multiplied by alpha, for a browser source.
    is_transparent: bool = False
    # Folder and beginning of the name of a video file, empty for the other outputs. Another folder or
    # project is for the next recording, so it does not make the mode different.
    file: str = field(default="", compare=False)

    @property
    def shape(self) -> tuple[int, int, int]:
        """Of a frame."""
        return self.height, self.width, 4 if self.is_transparent else 3

    @classmethod
    def from_control(cls, message: dict[str, Any]) -> Mode:
        device = message.get("device", "")
        if not isinstance(device, str):
            raise ValueError("'device' must be the name of a virtual camera")  # noqa: TRY004
        is_transparent = message.get("transparent", False)
        if not isinstance(is_transparent, bool):
            raise ValueError("'transparent' must be true or false")  # noqa: TRY004
        file = message.get("file", "")
        if not isinstance(file, str):
            raise ValueError("'file' must be the beginning of a path")  # noqa: TRY004
        try:
            size = int(message["width"]), int(message["height"])
            mode = cls(*size, float(message["fps"]), device, is_transparent, file)
        except (KeyError, TypeError, ValueError) as error:
            raise ValueError(f"bad output settings: {error!r}") from error
        if min(mode.width, mode.height, mode.fps) <= 0:
            raise ValueError("output size and FPS must be positive")
        return mode


class VirtualCamera:
    is_watched = True  # drivers do not tell

    def __init__(self, mode: Mode) -> None:
        import pyvirtualcam

        try:
            self._camera = pyvirtualcam.Camera(
                mode.width, mode.height, mode.fps, device=mode.device or None
            )
        except (RuntimeError, OSError) as error:
            log.info("pyvirtualcam: %s", error)
            problem = find_problem()
            can_install = installable()
            if problem is None:
                problem = f"Cannot open the virtual camera: {error}\n{instructions()}"
            raise OutputError(problem, can_install) from error
        self.name = str(self._camera.device)

    def send(self, frame: Frame) -> None:
        self._camera.send(frame)

    def close(self) -> None:
        self._camera.close()


class NullSink:
    """Takes frames without a virtual camera, to test and measure the pipeline."""

    name = "none (dry run)"
    is_watched = True

    def __init__(self, mode: Mode) -> None:
        pass

    def send(self, frame: Frame) -> None:
        pass

    def close(self) -> None:
        pass
