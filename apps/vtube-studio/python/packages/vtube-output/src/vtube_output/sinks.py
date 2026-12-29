"""Where the frames of an output go."""

from __future__ import annotations

import logging
from dataclasses import dataclass, field
from typing import Any, Protocol, runtime_checkable

import numpy as np
import numpy.typing as npt

from .audio_buffer import Samples
from .driver import installable
from .environment import find_problem, instructions

log = logging.getLogger("vtube.output")

HOST = "127.0.0.1"
MAX_DELAY_MS = 1000.0  # the waiting frames are kept in memory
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

    def send(self, frame: Frame, timestamp_us: int = 0) -> None:
        """`timestamp_us` is when the camera took the frame."""
        ...

    def close(self) -> None: ...


@runtime_checkable
class SoundSink(Protocol):
    """A sink that takes the sound together with the picture."""

    def hear(self, samples: Samples, timestamp_us: int, sequence: int) -> None:
        """Called from the thread that receives the packets."""
        ...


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
    # The video gets the sound of the application. Only when the user asked for it.
    has_sound: bool = False
    # How long a frame waits before it is sent. Another delay does not open the output again.
    delay_ms: float = field(default=0.0, compare=False)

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
        has_sound = message.get("sound", False)
        if not isinstance(has_sound, bool):
            raise ValueError("'sound' must be true or false")  # noqa: TRY004
        delay = message.get("delay_ms", 0.0)
        if isinstance(delay, bool) or not isinstance(delay, int | float):
            raise ValueError("'delay_ms' must be a number")  # noqa: TRY004
        if not 0 <= delay <= MAX_DELAY_MS:
            raise ValueError(f"'delay_ms' must be from 0 to {MAX_DELAY_MS:g}")
        try:
            size = int(message["width"]), int(message["height"])
            mode = cls(
                *size, float(message["fps"]), device, is_transparent, file, has_sound, float(delay)
            )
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

    def send(self, frame: Frame, timestamp_us: int = 0) -> None:
        self._camera.send(frame)

    def close(self) -> None:
        self._camera.close()


class NullSink:
    """Takes frames without a virtual camera, to test and measure the pipeline."""

    name = "none (dry run)"
    is_watched = True

    def __init__(self, mode: Mode) -> None:
        pass

    def send(self, frame: Frame, timestamp_us: int = 0) -> None:
        pass

    def close(self) -> None:
        pass
