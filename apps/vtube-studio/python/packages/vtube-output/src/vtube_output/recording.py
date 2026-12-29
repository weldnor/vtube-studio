"""The picture in an MP4 file."""

from __future__ import annotations

import logging
import time
from datetime import datetime
from fractions import Fraction
from pathlib import Path

from .sinks import Frame, Mode, OutputError

log = logging.getLogger("vtube.output")

# Fast enough to go along with a call; 20 looks the same as the source for a camera. With B-frames
# the times in a fragmented file are shifted.
ENCODER_OPTIONS = {"preset": "veryfast", "crf": "20", "bf": "0"}
# Whole fragments go to the disk at once, not when a buffer is full.
FILE_OPTIONS = {"movflags": "hybrid_fragmented", "flush_packets": "1"}
# A crash loses at most this much: the file is readable up to the last key frame.
KEY_FRAME_S = 2
# Frames come a little earlier or later than planned. More than this is a real gap or a real rush.
MAX_DRIFT = 1.5  # frames


class Recording:
    """Writes H.264 without sound. The file can be played even if the process is killed: it is
    written in fragments and becomes an ordinary MP4 when it is closed."""

    is_watched = True

    def __init__(self, mode: Mode) -> None:
        import av
        from av.video.reformatter import ColorPrimaries, ColorRange, Colorspace, ColorTrc

        # H.264 with the usual kind of color needs an even size.
        self._width, self._height = mode.width - mode.width % 2, mode.height - mode.height % 2
        self._fps = mode.fps
        self._number = -1  # of the last frame
        self._started = 0.0
        path = free_path(mode.file)
        try:
            path.parent.mkdir(parents=True, exist_ok=True)
            self._container = av.open(str(path), "w", format="mp4", options=FILE_OPTIONS)
        except OSError as error:
            raise OutputError(f"Cannot create the file '{path}': {error.strerror}") from error
        rate = Fraction(mode.fps).limit_denominator(1001)
        stream = self._container.add_stream("libx264", rate=rate, options=ENCODER_OPTIONS)
        context = stream.codec_context
        context.width, context.height, context.pix_fmt = self._width, self._height, "yuv420p"
        context.gop_size = max(1, round(mode.fps * KEY_FRAME_S))
        context.colorspace = Colorspace.ITU709
        context.color_primaries = ColorPrimaries.BT709
        context.color_trc = ColorTrc.BT709
        context.color_range = ColorRange.MPEG
        self._stream = stream
        self._time_base = 1 / rate
        self._path = path
        self.name = str(path)

    def send(self, frame: Frame) -> None:
        import av
        from av.video.reformatter import Colorspace

        number = self._next_number(time.monotonic())
        if number is None:
            return
        picture = av.VideoFrame.from_ndarray(
            frame[: self._height, : self._width].copy(order="C"), format="rgb24"
        ).reformat(format="yuv420p", dst_colorspace=Colorspace.ITU709)
        picture.pts, picture.time_base = number, self._time_base
        self._container.mux(self._stream.encode(picture))

    def _next_number(self, now: float) -> int | None:
        """Place of a frame in the video, or None when there is no place for it yet. The video lasts
        as long as the recording did, also when frames were late."""
        if self._number < 0:
            self._started = now
        planned = (now - self._started) * self._fps
        number = self._number + 1
        if number - planned > MAX_DRIFT:
            return None
        if planned - number > MAX_DRIFT:
            number = round(planned)
        self._number = number
        return number

    def close(self) -> None:
        try:
            if self._number >= 0:
                self._container.mux(self._stream.encode(None))
        finally:
            self._container.close()
            if self._number < 0:  # stopped before the first frame
                self._path.unlink(missing_ok=True)


def free_path(start: str, now: datetime | None = None) -> Path:
    """`start` is the folder and the beginning of the name."""
    if not Path(start).is_absolute():
        raise OutputError(f"The folder for videos must be a full path, not '{start}'.")
    stem = f"{start} {now or datetime.now():%Y-%m-%d %H-%M-%S}"
    path, number = Path(f"{stem}.mp4"), 1
    while path.exists():
        number += 1
        path = Path(f"{stem} ({number}).mp4")
    return path
