"""MediaPipe analyses. Each one runs in its own thread on the freshest frame."""

from __future__ import annotations

import logging
import math
import threading
import time
from collections.abc import Callable, Mapping, Sequence
from concurrent.futures import ThreadPoolExecutor
from typing import Any, Protocol

import cv2
import mediapipe as mp
import numpy as np
import numpy.typing as npt
from mediapipe.tasks import python as tasks
from mediapipe.tasks.python import vision
from vtube_protocol import (
    FACE_MOVEMENTS,
    PacketType,
    pack_expression,
    pack_image,
    pack_pose,
    prefer_low_latency,
)

from . import models
from .cameras import Frame
from .smoothing import FaceSmoother, MaskSmoother, PoseSmoother

log = logging.getLogger("vtube.tracker")

MASK_SIZE = (256, 144)
CHECK_SIZE = (192, 192)
# The model input is small, so a smaller frame is enough for the landmarks too.
LANDMARKS_MAX_WIDTH = 640
# Pause before a failed analysis is started again.
RETRY_S = 5.0


Packets = Mapping[PacketType, bytes]


class Analyzer(Protocol):
    def process(self, frame: Frame, frame_id: int, timestamp_us: int) -> Packets:
        """Analyse an RGB frame and return the packets to send."""

    def close(self) -> None: ...


def mp_image(frame: npt.NDArray[Any]) -> mp.Image:
    return mp.Image(
        image_format=mp.ImageFormat.SRGB, data=np.ascontiguousarray(frame, dtype=np.uint8)
    )


def shrink(frame: Frame) -> Frame:
    """The frame for a model that looks for landmarks."""
    height, width = frame.shape[:2]
    if width <= LANDMARKS_MAX_WIDTH:
        return frame
    size = (LANDMARKS_MAX_WIDTH, round(height * LANDMARKS_MAX_WIDTH / width))
    return cv2.resize(frame, size, interpolation=cv2.INTER_AREA).astype(np.uint8)


class Clock:
    """Strictly increasing milliseconds, as the MediaPipe video mode requires."""

    def __init__(self) -> None:
        self._last = -1

    def __call__(self, timestamp_us: int) -> int:
        self._last = max(self._last + 1, timestamp_us // 1000)
        return self._last


class SecondOpinion:
    """Another model for the person mask. It runs beside the first one, in a thread of its own."""

    def __init__(self) -> None:
        data = np.frombuffer(models.fetch(models.SEGMENTER_CHECK), dtype=np.uint8)
        self._net = cv2.dnn.readNetFromONNX(data)
        self._thread = ThreadPoolExecutor(1, thread_name_prefix="mask-check")

    def start(self, frame: Frame) -> Callable[[], npt.NDArray[np.float32]]:
        """Returns a function that waits for the result, 0 to 1 at `MASK_SIZE`."""
        return self._thread.submit(self._run, frame).result

    def _run(self, frame: Frame) -> npt.NDArray[np.float32]:
        small = cv2.resize(frame, CHECK_SIZE, interpolation=cv2.INTER_AREA)
        self._net.setInput(cv2.dnn.blobFromImage(small, 2.0 / 255.0, mean=(127.5, 127.5, 127.5)))
        person = np.asarray(self._net.forward(), dtype=np.float32)[0, 1]
        resized = cv2.resize(person, MASK_SIZE, interpolation=cv2.INTER_LINEAR)
        return np.clip(np.asarray(resized, dtype=np.float32), 0.0, 1.0)

    def close(self) -> None:
        self._thread.shutdown()


class MaskAnalyzer:
    def __init__(self, is_accurate: Callable[[], bool] = lambda: False) -> None:
        """`is_accurate` is asked for every frame: then two models must agree on the person."""
        self._is_accurate = is_accurate
        self._second = SecondOpinion() if is_accurate() else None
        self._clock = Clock()
        self._smoother = MaskSmoother()
        self._segmenter = vision.ImageSegmenter.create_from_options(
            vision.ImageSegmenterOptions(
                base_options=tasks.BaseOptions(model_asset_buffer=models.fetch(models.SEGMENTER)),
                running_mode=vision.RunningMode.VIDEO,
                output_confidence_masks=True,
                output_category_mask=False,
            )
        )

    def mask(self, frame: Frame, timestamp_us: int) -> Frame:
        """The smoothed person mask, 255 is the person."""
        wait = self._ask_second(frame)
        small = cv2.resize(frame, MASK_SIZE, interpolation=cv2.INTER_AREA)
        result = self._segmenter.segment_for_video(mp_image(small), self._clock(timestamp_us))
        # The last mask is the person, whether or not the model also has a background class.
        confidence = np.squeeze(result.confidence_masks[-1].numpy_view())
        confidence = np.clip(confidence, 0.0, 1.0)
        if wait is not None:
            # The models are wrong in different places: what only one of them sees becomes weak.
            confidence = np.sqrt(confidence * wait())
        smooth = self._smoother(confidence, timestamp_us / 1e6)
        mask: Frame = (smooth * 255.0 + 0.5).astype(np.uint8)
        return mask

    def _ask_second(self, frame: Frame) -> Callable[[], npt.NDArray[np.float32]] | None:
        if not self._is_accurate():
            self._drop_second()
            return None
        if self._second is None:
            self._second = SecondOpinion()
        return self._second.start(frame)

    def _drop_second(self) -> None:
        if self._second is not None:
            self._second.close()
            self._second = None

    def process(self, frame: Frame, frame_id: int, timestamp_us: int) -> Packets:
        mask = self.mask(frame, timestamp_us)
        height, width = mask.shape
        packet = pack_image(PacketType.MASK, frame_id, timestamp_us, width, height, mask.tobytes())
        return {PacketType.MASK: packet}

    def close(self) -> None:
        self._drop_second()
        self._segmenter.close()


class PoseAnalyzer:
    """The pose of the head and, on request, the expression of the face: one model gives both."""

    def __init__(
        self, smoothing: Callable[[], float] = lambda: 0.5, with_expression: bool = False
    ) -> None:
        """`smoothing` is asked for every frame: the strength changes without a restart."""
        self._with_expression = with_expression
        # The strength of every movement in `FACE_MOVEMENTS`, zeros without a face.
        self.expression = np.zeros(len(FACE_MOVEMENTS))
        self._face_smoother = FaceSmoother(FACE_MOVEMENTS)
        self._clock = Clock()
        self._smoothing = smoothing
        self._strength = smoothing()
        self._smoother = PoseSmoother(self._strength)
        self._matrix = np.eye(4)
        self._logged_at = 0.0
        self._landmarker = vision.FaceLandmarker.create_from_options(
            vision.FaceLandmarkerOptions(
                base_options=tasks.BaseOptions(
                    model_asset_buffer=models.fetch(models.FACE_LANDMARKER)
                ),
                running_mode=vision.RunningMode.VIDEO,
                num_faces=1,
                output_facial_transformation_matrixes=True,
                output_face_blendshapes=with_expression,
            )
        )

    def pose(self, frame: Frame, timestamp_us: int) -> tuple[np.ndarray, bool]:
        """The smoothed face matrix and whether a face is visible now."""
        frame = shrink(frame)
        result = self._landmarker.detect_for_video(mp_image(frame), self._clock(timestamp_us))
        matrixes = result.facial_transformation_matrixes
        self._read_expression(result.face_blendshapes if matrixes else None, timestamp_us / 1e6)
        if not matrixes:
            return self._matrix, False
        if (strength := self._smoothing()) != self._strength:
            self._strength = strength
            self._smoother.set_strength(strength)
        raw = np.asarray(matrixes[0], dtype=np.float64)
        self._matrix = self._smoother(raw, timestamp_us / 1e6)
        return self._matrix, True

    def _read_expression(self, faces: Sequence[Any] | None, time_s: float) -> None:
        if not faces:
            self._face_smoother.reset()
            self.expression = np.zeros(len(FACE_MOVEMENTS))
            return
        # The model calls left what is left for the person.
        scores = {category.category_name: category.score for category in faces[0]}
        raw = np.array([scores[name] for name in FACE_MOVEMENTS], dtype=np.float64)
        self.expression = np.clip(self._face_smoother(raw, time_s), 0.0, 1.0)

    def process(self, frame: Frame, frame_id: int, timestamp_us: int) -> Packets:
        matrix, found = self.pose(frame, timestamp_us)
        if time.monotonic() - self._logged_at >= 1.0:
            self._logged_at = time.monotonic()
            log.info("pose: found=%s yaw=%.1f deg", found, yaw_degrees(matrix))
        flat = matrix.flatten(order="F").tolist()
        packets = {PacketType.POSE: pack_pose(frame_id, timestamp_us, flat, found)}
        if self._with_expression:
            packets[PacketType.EXPRESSION] = pack_expression(
                frame_id, timestamp_us, self.expression.tolist(), found
            )
        return packets

    def close(self) -> None:
        self._landmarker.close()


def yaw_degrees(matrix: np.ndarray) -> float:
    """Head turn around the vertical axis."""
    return math.degrees(math.atan2(matrix[0, 2], matrix[2, 2]))


class AnalysisWorker:
    """Runs one analyzer in a thread; frames that come while it is busy are skipped."""

    def __init__(
        self,
        name: str,
        create: Callable[[], Analyzer],
        publish: Callable[[PacketType, bytes], None],
        on_error: Callable[[str], None],
        on_recovered: Callable[[], None],
    ) -> None:
        self.name = name
        self._create = create
        self._publish = publish
        self._on_error = on_error
        self._on_recovered = on_recovered
        self._recovered = False
        self._condition = threading.Condition()
        self._latest: tuple[Frame, int, int] | None = None
        self._stopped = False
        self._durations: list[float] = []
        self._thread = threading.Thread(target=self._run, name=f"analysis-{name}", daemon=True)
        self._thread.start()

    def submit(self, frame: Frame, frame_id: int, timestamp_us: int) -> None:
        with self._condition:
            self._latest = (frame, frame_id, timestamp_us)
            self._condition.notify()

    def take_durations(self) -> list[float]:
        """Seconds spent on each frame since the last call."""
        durations, self._durations = self._durations, []
        return durations

    def stop(self) -> None:
        with self._condition:
            self._stopped = True
            self._condition.notify()
        self._thread.join(timeout=5)

    def _run(self) -> None:
        """Work until stopped. A failed analyzer is created again after a pause."""
        prefer_low_latency()
        reported = ""
        while not self._stopped:
            error = self._analyze(reported != "")
            if error is None:
                return
            if self._recovered:
                reported = ""
            if error != reported and not self._stopped:
                reported = error
                self._on_error(error)
            with self._condition:
                self._condition.wait_for(lambda: self._stopped, timeout=RETRY_S)

    def _analyze(self, is_failed: bool) -> str | None:
        """Returns an error text, or None when the worker is stopped."""
        self._recovered = False
        try:
            analyzer = self._create()
        except Exception as error:
            log.exception("cannot start analysis '%s'", self.name)
            return f"Cannot start analysis '{self.name}': {error}"
        try:
            while True:
                with self._condition:
                    self._condition.wait_for(lambda: self._stopped or self._latest is not None)
                    if self._stopped or self._latest is None:
                        return None
                    frame, frame_id, timestamp_us = self._latest
                    self._latest = None
                started = time.perf_counter()
                packets = analyzer.process(frame, frame_id, timestamp_us)
                self._durations.append(time.perf_counter() - started)
                if is_failed and not self._recovered:
                    self._recovered = True
                    self._on_recovered()
                for packet_type, packet in packets.items():
                    self._publish(packet_type, packet)
        except Exception as error:
            log.exception("analysis '%s' failed", self.name)
            return f"Analysis '{self.name}' failed: {error}"
        finally:
            analyzer.close()
