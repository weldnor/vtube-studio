"""Draw godot/assets/avatar/*.png, the person of the template "2D avatar". No third-party license.

The middle of the head is at the neck: a picture turns around its middle, and a head tilts there.
Ten pixels are one percent of the frame height in the template.

Run from python/: uv run python ../scripts/make_avatar_2d.py
"""

from __future__ import annotations

from collections.abc import Sequence
from pathlib import Path

import cv2
import numpy as np

TARGET = Path(__file__).parents[1] / "godot" / "assets" / "avatar"
SAMPLES = 4  # along each axis of a pixel

Point = tuple[float, float]
SKIN, SHADE, BLUSH = "#f6cfb2", "#e3ae8d", "#f0a493"
HAIR, HAIR_LIGHT = "#5a3a5e", "#7a5480"
SHIRT, SHIRT_DARK, WHITE, DARK = "#3f8f8a", "#2f6f6c", "#ffffff", "#33253a"
MOUTH, TONGUE = "#8c2f3f", "#e2747c"


class Picture:
    """Shapes in pixels of the result, drawn over one another."""

    def __init__(self, width: int, height: int) -> None:
        self.color = np.zeros((height * SAMPLES, width * SAMPLES, 3), np.float32)
        self.alpha = np.zeros((height * SAMPLES, width * SAMPLES), np.float32)

    def _paint(self, shape: np.ndarray, color: str) -> None:
        inside = shape > 0
        self.color[inside] = [int(color[i : i + 2], 16) for i in (5, 3, 1)]  # BGR
        self.alpha[inside] = 1.0

    def _blank(self) -> np.ndarray:
        return np.zeros(self.alpha.shape, np.uint8)

    def ellipse(
        self, centre: Point, axes: Point, color: str, start: float = 0, end: float = 360
    ) -> None:
        shape = self._blank()
        middle = (round(centre[0] * SAMPLES), round(centre[1] * SAMPLES))
        size = (round(axes[0] * SAMPLES), round(axes[1] * SAMPLES))
        cv2.ellipse(shape, middle, size, 0, start, end, 1, -1)
        self._paint(shape, color)

    def arc(
        self, centre: Point, axes: Point, start: float, end: float, width: float, color: str
    ) -> None:
        angles = np.radians(np.linspace(start, end, 60))
        points = np.stack(
            [centre[0] + axes[0] * np.cos(angles), centre[1] + axes[1] * np.sin(angles)], axis=1
        )
        shape = self._blank()
        line = [np.round(points * SAMPLES).astype(np.int32)]
        cv2.polylines(shape, line, False, 1, round(width * SAMPLES))
        for point in (line[0][0], line[0][-1]):
            cv2.circle(shape, point.tolist(), round(width * SAMPLES / 2), 1, -1)
        self._paint(shape, color)

    def polygon(self, points: Sequence[Point], color: str) -> None:
        shape = self._blank()
        cv2.fillPoly(shape, [np.round(np.array(points) * SAMPLES).astype(np.int32)], 1)
        self._paint(shape, color)

    def save(self, name: str) -> None:
        height, width = (size // SAMPLES for size in self.alpha.shape)
        grid = (height, SAMPLES, width, SAMPLES)
        alpha = self.alpha.reshape(grid).mean(axis=(1, 3))
        color = (self.color * self.alpha[:, :, None]).reshape(*grid, 3).mean(axis=(1, 3))
        color /= np.maximum(alpha, 1e-6)[:, :, None]
        image = np.dstack([color, alpha * 255.0])
        TARGET.mkdir(parents=True, exist_ok=True)
        cv2.imwrite(str(TARGET / f"{name}.png"), np.round(image).astype(np.uint8))


def body() -> None:
    picture = Picture(800, 500)
    picture.ellipse((400, 420), (330, 270), SHIRT)
    picture.polygon([(70, 420), (730, 420), (760, 500), (40, 500)], SHIRT)
    picture.arc((400, 520), (215, 250), 200, 212, 7, SHIRT_DARK)
    picture.arc((400, 520), (215, 250), 328, 340, 7, SHIRT_DARK)
    picture.ellipse((400, 165), (105, 62), SHIRT_DARK)
    picture.ellipse((400, 155), (84, 52), SHADE)
    picture.polygon([(345, 60), (455, 60), (462, 160), (338, 160)], SHADE)
    picture.save("body")


def head() -> None:
    picture = Picture(800, 800)
    picture.ellipse((400, 200), (205, 195), HAIR)
    picture.polygon([(195, 200), (605, 200), (590, 370), (210, 370)], HAIR)
    picture.ellipse((240, 370), (32, 36), HAIR)
    picture.ellipse((560, 370), (32, 36), HAIR)
    picture.ellipse((232, 232), (26, 36), SHADE)
    picture.ellipse((568, 232), (26, 36), SHADE)
    picture.ellipse((400, 220), (165, 172), SKIN)
    picture.ellipse((290, 285), (32, 18), BLUSH)
    picture.ellipse((510, 285), (32, 18), BLUSH)
    picture.arc((400, 258), (12, 9), 20, 160, 5, SHADE)
    picture.save("head")


def hair() -> None:
    picture = Picture(800, 800)
    picture.ellipse((400, 178), (190, 160), HAIR, 180, 360)
    picture.polygon([(210, 176), (300, 176), (262, 215), (216, 268)], HAIR)
    picture.polygon([(500, 176), (590, 176), (584, 268), (538, 215)], HAIR)
    for left, tip in ((285, 330), (365, 385), (440, 470)):
        picture.polygon([(left, 170), (left + 95, 170), (tip, 206)], HAIR)
    picture.arc((400, 170), (140, 108), 215, 262, 12, HAIR_LIGHT)
    picture.save("hair")


def eyes() -> None:
    is_open, closed = Picture(320, 100), Picture(320, 100)
    for x in (85, 235):
        is_open.ellipse((x, 54), (33, 40), WHITE)
        is_open.ellipse((x, 57), (23, 31), DARK)
        is_open.ellipse((x + 8, 43), (8, 10), WHITE)
        is_open.arc((x, 54), (35, 41), 200, 340, 7, DARK)
        closed.arc((x, 48), (33, 20), 15, 165, 7, DARK)
    is_open.save("eyes_open")
    closed.save("eyes_closed")


def mouths() -> None:
    is_open, closed = Picture(160, 100), Picture(160, 100)
    is_open.ellipse((80, 34), (45, 50), MOUTH, 0, 180)
    is_open.ellipse((80, 72), (24, 11), TONGUE)
    is_open.arc((80, 34), (45, 50), 0, 180, 5, DARK)
    is_open.polygon([(40, 33), (120, 33), (114, 44), (46, 44)], WHITE)
    is_open.polygon([(33, 30), (127, 30), (127, 35), (33, 35)], DARK)
    closed.arc((80, 24), (36, 22), 20, 160, 7, DARK)
    is_open.save("mouth_open")
    closed.save("mouth_closed")


if __name__ == "__main__":
    for draw in (body, head, hair, eyes, mouths):
        draw()
    print(f"wrote {TARGET}")
