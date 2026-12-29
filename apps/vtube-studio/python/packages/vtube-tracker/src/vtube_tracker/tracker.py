"""The tracker itself: settings from `control`, the capture loop and the analyses."""

from __future__ import annotations

import logging
import threading
import time
from collections.abc import Callable, Mapping
from dataclasses import dataclass
from typing import Any

import cv2
import numpy as np
from vtube_protocol import PacketType, now_us, pack_image, prefer_low_latency, summarize_ms

from .analysis import AnalysisWorker, Analyzer, MaskAnalyzer, PoseAnalyzer
from .cameras import (
    Camera,
    CameraError,
    CameraRequest,
    Frame,
    list_cameras,
    open_camera,
    open_video,
)
from .hands import HandAnalyzer
from .server import Connection, Server

log = logging.getLogger("vtube.tracker")

RETRY_S = 1.0
MASK_QUALITIES = ("fast", "accurate")
ANALYSES = ("mask", "pose", "expression", "hands")


@dataclass(frozen=True, slots=True)
class Settings:
    camera: CameraRequest
    analyses: frozenset[str]
    pose_smoothing: float = 0.5
    mask_quality: str = "fast"

    @classmethod
    def from_control(cls, message: Mapping[str, Any]) -> Settings:
        """Raises ValueError with a readable text."""
        device = message.get("camera", 0)
        if isinstance(device, float) and device.is_integer():
            device = int(device)  # JSON from Godot may turn integers into floats
        if isinstance(device, bool) or not isinstance(device, int | str):
            raise ValueError("'camera' must be an index or a name")  # noqa: TRY004
        try:
            request = CameraRequest(
                device,
                int(message.get("width", 1280)),
                int(message.get("height", 720)),
                float(message.get("fps", 30)),
            )
            smoothing = float(message.get("pose_smoothing", 0.5))
            analyses = frozenset(message.get("analyses", []))
        except TypeError as error:
            raise ValueError(f"bad settings: {error}") from error
        if min(request.width, request.height, request.fps) <= 0:
            raise ValueError("camera size and FPS must be positive")
        if unknown := analyses - set(ANALYSES):
            raise ValueError(f"unknown analyses: {', '.join(sorted(map(str, unknown)))}")
        quality = message.get("mask_quality", "fast")
        if quality not in MASK_QUALITIES:
            raise ValueError(f"'mask_quality' must be one of: {', '.join(MASK_QUALITIES)}")
        if "expression" in analyses:
            analyses |= {"pose"}  # both come from one model
        return cls(request, analyses, smoothing, quality)


# The factory gets a function: settings that change later must not need a new analyzer.
AnalyzerFactory = Callable[[Callable[[], Settings]], Analyzer]
DEFAULT_ANALYZERS: dict[str, AnalyzerFactory] = {
    "mask": lambda settings: MaskAnalyzer(lambda: settings().mask_quality == "accurate"),
    "pose": lambda settings: PoseAnalyzer(
        lambda: settings().pose_smoothing, "expression" in settings().analyses
    ),
    "hands": lambda settings: HandAnalyzer(lambda: settings().pose_smoothing),
}


class Tracker:
    def __init__(
        self,
        port: int,
        *,
        video: str | None = None,
        camera_override: str | None = None,
        analyzers: Mapping[str, AnalyzerFactory] = DEFAULT_ANALYZERS,
    ) -> None:
        self._video = video
        self._camera_override = camera_override
        self._analyzers = analyzers
        self._condition = threading.Condition()
        self._settings: Settings | None = None
        self._generation = 0
        self._stopped = False
        # Used only by the capture thread; analyzers read `_applied`.
        self._applied: Settings | None = None
        self._camera: Camera | None = None
        self._workers: dict[str, AnalysisWorker] = {}
        self._with_expression = False
        self._frame_id = 0
        self.server = Server(port, self._on_control, self._on_disconnect)

    def run(self) -> None:
        threading.Thread(target=self.server.serve_forever, name="server", daemon=True).start()
        try:
            while True:
                with self._condition:
                    self._condition.wait_for(
                        lambda: self._stopped or self._settings or self._applied, timeout=0.5
                    )
                    if self._stopped:
                        return
                    settings, generation = self._settings, self._generation
                if settings:
                    self._run_settings(settings, generation)
                elif self._applied:
                    self._release()
        finally:
            self._release()
            self.server.close()

    def stop(self) -> None:
        with self._condition:
            self._stopped = True
            self._generation += 1
            self._condition.notify_all()

    def _on_control(self, connection: Connection, message: dict[str, Any]) -> None:
        if message.get("type") == "close":
            self._on_disconnect()  # the project has no camera
            return
        if message.get("type") == "list_cameras":
            cameras = [{"index": c.index, "name": c.name} for c in list_cameras()]
            connection.control({"type": "cameras", "cameras": cameras})
            return
        if message.get("type") != "configure":
            return
        try:
            settings = Settings.from_control(message)
        except ValueError as error:
            connection.control(
                {"type": "error", "code": "bad_settings", "message": f"Tracker: {error}"}
            )
            return
        with self._condition:
            self._settings = settings
            self._generation += 1
            self._condition.notify_all()

    def _on_disconnect(self) -> None:
        """Release the camera: nobody watches it."""
        with self._condition:
            self._settings = None
            self._generation += 1
            self._condition.notify_all()

    def _is_current(self, generation: int) -> bool:
        return self._generation == generation

    def _open(self, settings: Settings) -> Camera:
        if self._video:
            return open_video(self._video)
        request = settings.camera
        if self._camera_override is not None:
            request = CameraRequest(
                self._camera_override, request.width, request.height, request.fps
            )
        return open_camera(request)

    def _release(self) -> None:
        self._close_camera()
        self._set_analyses(frozenset())
        self._applied = None

    def _close_camera(self) -> None:
        if self._camera:
            self._camera.close()
            self._camera = None

    def _set_analyses(self, names: frozenset[str]) -> None:
        """Start and stop only what changed: loading a model takes time."""
        gone = self._workers.keys() - names
        # The expression comes from the worker "pose", which asks for it only at the start.
        if ("expression" in names) != self._with_expression and "pose" in self._workers:
            gone |= {"pose"}
        self._with_expression = "expression" in names
        for name in gone:
            self._workers.pop(name).stop()
        for name in ANALYSES:
            if name in names and name != "expression" and name not in self._workers:
                self._workers[name] = AnalysisWorker(
                    name,
                    lambda name=name: self._analyzers[name](self._current),  # type: ignore[misc]
                    self.server.publish,
                    lambda text, name=name: self.server.control(  # type: ignore[misc]
                        {
                            "type": "error",
                            "code": "analysis_failed",
                            "analysis": name,
                            "message": text,
                        }
                    ),
                    lambda name=name: self.server.control(  # type: ignore[misc]
                        {"type": "ack", "of": "analysis", "analysis": name}
                    ),
                )

    def _current(self) -> Settings:
        settings = self._applied
        if settings is None:
            raise RuntimeError("the tracker has no settings")
        return settings

    def _run_settings(self, settings: Settings, generation: int) -> None:
        """Capture with these settings until they change; reopen a lost camera.

        The camera stays open for the next settings, which often ask for the same one.
        """
        if self._applied and self._applied.camera != settings.camera:
            self._close_camera()
        self._applied = settings
        self._set_analyses(settings.analyses)
        reported = ""
        while self._is_current(generation):
            try:
                self._camera = camera = self._camera or self._open(settings)
            except CameraError as error:
                if str(error) != reported:
                    reported = str(error)
                    log.error("%s", reported)
                    self.server.control(
                        {"type": "error", "code": "camera_unavailable", "message": reported}
                    )
            else:
                reported = ""
                self._capture(camera, settings, generation)
                if not self._is_current(generation):
                    return
                self._close_camera()
                log.warning("camera '%s' stopped, reconnecting", camera.name)
                self.server.control(
                    {
                        "type": "error",
                        "code": "camera_lost",
                        "message": f"Camera '{camera.name}' stopped. Reconnecting...",
                    }
                )
            with self._condition:
                self._condition.wait_for(lambda: not self._is_current(generation), timeout=RETRY_S)

    def _capture(self, camera: Camera, settings: Settings, generation: int) -> None:
        """Returns when the settings change or the camera is gone."""
        prefer_low_latency()
        self.server.control(
            {
                "type": "ack",
                "of": "configure",
                "camera": {
                    "name": camera.name,
                    "width": camera.width,
                    "height": camera.height,
                    "fps": camera.fps,
                },
            }
        )
        frames = 0
        busy: list[float] = []
        started = next_log = next_frame = time.perf_counter()
        next_log += 1.0
        while self._is_current(generation):
            if camera.is_file:
                # A file has no pace of its own.
                next_frame = max(next_frame + 1.0 / settings.camera.fps, time.perf_counter() - 0.1)
                time.sleep(max(0.0, next_frame - time.perf_counter()))
            bgr = camera.read()
            if bgr is None:
                return
            timestamp_us = now_us()
            self._frame_id += 1
            frame_id = self._frame_id
            frame: Frame = np.asarray(cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB), dtype=np.uint8)
            height, width = frame.shape[:2]
            self.server.publish(
                PacketType.VIDEO,
                pack_image(
                    PacketType.VIDEO, frame_id, timestamp_us, width, height, frame.tobytes()
                ),
            )
            for worker in self._workers.values():
                worker.submit(frame, frame_id, timestamp_us)
            frames += 1
            end = time.perf_counter()
            busy.append(now_us() - timestamp_us)
            if end >= next_log:
                self._log_stats(frames / (end - started), busy)
                started, next_log, frames, busy = end, end + 1.0, 0, []

    def _log_stats(self, fps: float, busy: list[float]) -> None:
        capture = summarize_ms(busy)
        parts = [f"fps={fps:.1f}", f"capture->tracker={capture['mean']}/{capture['p95']}ms"]
        for worker in self._workers.values():
            if durations := worker.take_durations():
                model = summarize_ms([seconds * 1e6 for seconds in durations])
                parts.append(f"{worker.name}={model['mean']}/{model['p95']}ms x{len(durations)}")
        log.info("stats: %s", " ".join(parts))
        self.server.control({"type": "stats", "fps": round(fps, 1), "capture_tracker": capture})
