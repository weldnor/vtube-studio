"""Draw godot/templates/*.png, the pictures of the templates. No third-party license.

The start screen shows them 62 pixels wide, so the shapes are few and large.

Run from python/: uv run python ../scripts/make_template_pictures.py
"""

from __future__ import annotations

from pathlib import Path

import cv2
import numpy as np
from make_avatar_2d import SAMPLES, Picture, Point

TARGET = Path(__file__).parents[1] / "godot" / "templates"
AVATAR = Path(__file__).parents[1] / "godot" / "assets" / "avatar"
WIDTH, HEIGHT = 320, 180
MIDDLE = WIDTH / 2

SKIN, SHADE, HAIR = "#f2c4a2", "#dba27f", "#4a3546"
SHIRT, SHIRT_DARK = "#f2b134", "#d3922a"
WHITE, DARK = "#ffffff", "#262b3f"


class Card(Picture):
    """A whole picture with a background from one color at the top to another at the bottom."""

    def __init__(self, top: str, bottom: str) -> None:
        super().__init__(WIDTH, HEIGHT)
        self.alpha[:] = 1.0
        amount = np.linspace(0, 1, HEIGHT * SAMPLES, dtype=np.float32)[:, None, None]
        self.color[:] = _bgr(top) * (1 - amount) + _bgr(bottom) * amount

    def box(self, x: float, y: float, width: float, height: float, color: str) -> None:
        right, bottom = x + width, y + height
        self.polygon([(x, y), (right, y), (right, bottom), (x, bottom)], color)

    def line(self, start: Point, end: Point, width: float, color: str) -> None:
        shape = self._blank()
        points = [tuple(round(value * SAMPLES) for value in point) for point in (start, end)]
        cv2.line(shape, points[0], points[1], 1, round(width * SAMPLES))
        self._paint(shape, color)

    def blur(self, sigma: float) -> None:
        self.color = cv2.GaussianBlur(self.color, (0, 0), sigma * SAMPLES)

    def paste(self, name: str, centre: Point, scale: float) -> None:
        """A part of the 2D avatar, scaled from its own pixels."""
        image = cv2.imread(str(AVATAR / f"{name}.png"), cv2.IMREAD_UNCHANGED)
        height, width = image.shape[:2]
        zoom = scale * SAMPLES
        x, y = centre[0] * SAMPLES - width * zoom / 2, centre[1] * SAMPLES - height * zoom / 2
        size = (WIDTH * SAMPLES, HEIGHT * SAMPLES)
        part = image.astype(np.float32)
        part[:, :, 3] /= 255.0
        part[:, :, :3] *= part[:, :, 3:]
        move = np.array([[zoom, 0, x], [0, zoom, y]], np.float32)
        part = cv2.warpAffine(part, move, size, flags=cv2.INTER_AREA)
        self.color = self.color * (1 - part[:, :, 3:]) + part[:, :, :3]

    def ball(self, centre: Point, axes: Point, color: str) -> None:
        """An ellipsoid with light from the top left and a highlight."""
        rows, columns = np.mgrid[0 : HEIGHT * SAMPLES, 0 : WIDTH * SAMPLES].astype(np.float32)
        x = (columns / SAMPLES - centre[0]) / axes[0]
        y = (rows / SAMPLES - centre[1]) / axes[1]
        inside = x**2 + y**2 < 1
        z = np.sqrt(np.maximum(1 - x**2 - y**2, 0))
        light = np.clip(-0.5 * x - 0.6 * y + 0.62 * z, 0, 1)
        shaded = _bgr(color) * (0.45 + 0.65 * light)[:, :, None]
        shaded += 150 * (light**24)[:, :, None]
        self.color[inside] = np.clip(shaded, 0, 255)[inside]

    def write(self, name: str) -> None:
        image = self.color.reshape(HEIGHT, SAMPLES, WIDTH, SAMPLES, 3).mean(axis=(1, 3))
        cv2.imwrite(str(TARGET / f"{name}.png"), np.round(image).astype(np.uint8))


def _bgr(color: str) -> np.ndarray:
    return np.array([int(color[i : i + 2], 16) for i in (5, 3, 1)], np.float32)


def _curve(start: Point, bend: Point, end: Point) -> list[Point]:
    steps = np.linspace(0, 1, 24)[:, None]
    points = (1 - steps) ** 2 * np.array(start) + 2 * steps * (1 - steps) * np.array(bend)
    points += steps**2 * np.array(end)
    return [(float(x), float(y)) for x, y in points]


def person(card: Card, x: float = MIDDLE) -> None:
    """The user of the camera: without a face, unlike the avatars."""
    card.ellipse((x, 192), (72, 62), SHIRT)
    card.ellipse((x, 133), (25, 13), SHIRT_DARK)
    card.box(x - 14, 105, 28, 26, SHADE)
    card.ellipse((x, 131), (14, 9), SHADE)
    card.ellipse((x, 68), (41, 39), HAIR)
    card.ellipse((x - 35, 84), (7, 10), SHADE)
    card.ellipse((x + 35, 84), (7, 10), SHADE)
    card.ellipse((x, 82), (34, 39), SKIN)
    card.ellipse((x, 62), (36, 25), HAIR, 180, 360)
    card.polygon([(x - 36, 60), (x + 36, 60), (x + 34, 74), (x + 8, 62), (x - 34, 76)], HAIR)


def background_blur() -> None:
    card = Card("#5f7fb8", "#39497c")
    card.box(18, 18, 74, 88, "#cfe6ff")
    card.box(228, 40, 80, 10, "#2b3560")
    for x, color in ((232, "#ff8a65"), (252, "#ffd166"), (272, "#6fd3b5"), (290, "#ff8a65")):
        card.box(x, 8, 15, 32, color)
    card.ellipse((262, 112), (26, 26), "#ffd98a")
    card.ellipse((50, 146), (30, 26), "#58b58f")
    card.blur(9)
    person(card)
    card.write("background-blur")


def virtual_background() -> None:
    card = Card("#58b9ea", "#d3f0f7")
    card.ellipse((264, 42), (22, 22), "#ffe08a")
    for x, y, size in ((52, 40, 15), (72, 34, 19), (93, 41, 14)):
        card.ellipse((x, y), (size, size * 0.8), WHITE)
    card.polygon([(-40, 180), (62, 66), (170, 180)], "#6f86b8")
    card.polygon([(62, 66), (40, 91), (54, 87), (64, 95), (74, 86), (85, 90)], WHITE)
    card.polygon([(150, 180), (256, 82), (370, 180)], "#8499c6")
    card.ellipse((60, 206), (170, 62), "#58b06c")
    card.ellipse((290, 210), (170, 62), "#459a5c")
    person(card)
    card.write("virtual-background")


def avatar_2d() -> None:
    card = Card("#8f7ae5", "#5d49b8")
    card.ellipse((MIDDLE, 92), (84, 84), "#a694f0")
    scale = 0.27
    card.paste("body", (MIDDLE, 180), scale)
    neck = 134.0
    card.paste("head", (MIDDLE, neck), scale)
    card.paste("eyes_open", (MIDDLE, neck - 160 * scale), scale)
    card.paste("mouth_open", (MIDDLE, neck - 80 * scale), scale)
    card.paste("hair", (MIDDLE, neck), scale)
    card.write("avatar-2d")


def avatar_3d() -> None:
    card = Card("#1f2f4d", "#2c4a70")
    for x in range(-400, 721, 56):  # the floor goes to a point behind the avatar
        card.line((MIDDLE + (x - MIDDLE) * 0.28, 116), (x, 180), 1.6, "#4f83b5")
    for y in (116, 125, 140, 163):
        card.line((0, y), (WIDTH, y), 1.6, "#4f83b5")
    card.ball((MIDDLE, 178), (50, 50), "#35b6a6")
    card.ball((MIDDLE - 39, 40), (16, 16), "#ff7f9f")
    card.ball((MIDDLE + 39, 40), (16, 16), "#ff7f9f")
    card.ball((MIDDLE, 78), (54, 51), "#ff9db5")
    for x in (MIDDLE - 19, MIDDLE + 19):
        card.ball((x, 78), (7.5, 11), "#2a2438")
    card.arc((MIDDLE, 94), (9, 7), 15, 165, 3.5, "#7d2f4b")
    # The axes of the scene editor.
    corner = (40.0, 146.0)
    for end, tip, color in (
        ((40, 106), [(31, 108), (49, 108), (40, 92)], "#7ddc6a"),
        ((78, 154), [(77, 145), (74, 163), (91, 157)], "#ff6464"),
        ((19, 162), [(13, 155), (24, 169), (8, 171)], "#5aa9ff"),
    ):
        card.line(corner, end, 5, color)
        card.polygon(tip, color)
    card.write("avatar-3d")


def new_year() -> None:
    card = Card("#23407f", "#4a78bd")
    card.ellipse((MIDDLE, 200), (260, 42), "#e8f2ff")
    card.box(262, 150, 14, 24, "#7a4b35")
    for top, half, bottom in ((38, 27, 86), (62, 38, 120), (92, 48, 156)):
        card.polygon([(269, top), (269 + half, bottom), (269 - half, bottom)], "#2f9e62")
    angles = np.radians(np.arange(10) * 36 - 90)
    radii = np.where(np.arange(10) % 2 == 0, 13, 5.5)
    star = np.stack([269 + radii * np.cos(angles), 36 + radii * np.sin(angles)], axis=1)
    card.polygon([(float(x), float(y)) for x, y in star], "#ffd54a")
    for x, y, color in (
        (262, 76, "#ff5d5d"),
        (280, 100, "#ffd54a"),
        (254, 112, "#7cc8ff"),
        (270, 134, "#ff5d5d"),
        (296, 144, "#7cc8ff"),
        (242, 145, "#ffd54a"),
    ):
        card.ellipse((x, y), (5, 5), color)
    person(card)
    red, x = "#e0363f", MIDDLE
    left = _curve((x - 38, 54), (x - 30, 2), (x + 10, 4))
    right = _curve((x + 10, 4), (x + 50, 4), (x + 60, 46))
    inner = _curve((x + 50, 48), (x + 46, 32), (x + 34, 30))
    card.polygon([*left, *right, *inner, (x + 38, 54)], red)
    card.ellipse((x + 56, 48), (11, 11), WHITE)
    card.line((x - 37, 54), (x + 37, 54), 17, WHITE)
    for side in (-37, 37):
        card.ellipse((x + side, 54), (8.5, 8.5), WHITE)
    for x, y, size in (
        (22, 26, 5),
        (64, 52, 4),
        (34, 84, 4),
        (88, 18, 4),
        (76, 104, 5),
        (22, 132, 5),
        (232, 20, 4),
        (304, 62, 5),
        (222, 66, 4),
        (306, 14, 4),
    ):
        card.ellipse((x, y), (size, size), WHITE)
    card.write("new-year")


def camera_only() -> None:
    card = Card("#4bb3a7", "#2c7f7d")
    card.ellipse((MIDDLE, 160), (54, 10), "#22696a")
    card.box(MIDDLE - 9, 120, 18, 34, "#3a4160")
    card.ellipse((MIDDLE, 156), (40, 9), "#3a4160")
    card.ellipse((MIDDLE, 80), (58, 58), "#f4f6fb")
    card.ellipse((MIDDLE, 80), (42, 42), DARK)
    card.ellipse((MIDDLE, 80), (30, 30), "#3f5fa8")
    card.ellipse((MIDDLE, 80), (16, 16), "#182040")
    card.ellipse((MIDDLE - 13, 66), (8, 8), WHITE)
    card.ellipse((MIDDLE, 30), (4, 4), "#4ade80")
    card.write("camera-only")


if __name__ == "__main__":
    for draw in (
        background_blur,
        virtual_background,
        avatar_2d,
        avatar_3d,
        new_year,
        camera_only,
    ):
        draw()
    print(f"wrote {TARGET}")
