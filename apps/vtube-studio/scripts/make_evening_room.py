"""Draw godot/assets/backgrounds/evening_room.jpg, so that it has no third-party license.

Run from python/: uv run python ../scripts/make_evening_room.py
"""

from __future__ import annotations

from pathlib import Path

import cv2
import numpy as np

TARGET = Path(__file__).parents[1] / "godot" / "assets" / "backgrounds" / "evening_room.jpg"
WIDTH, HEIGHT = 1920, 1080
FLOOR = 900
# Books on the shelves: colors in RGB.
BOOKS = [(150, 84, 62), (88, 104, 112), (186, 150, 96), (92, 76, 84), (122, 128, 96)]


def box(image: np.ndarray, x: int, y: int, width: int, height: int, color: tuple[int, ...]) -> None:
    cv2.rectangle(image, (x, y), (x + width, y + height), color, -1, cv2.LINE_AA)


def glow(image: np.ndarray, x: int, y: int, radius: float, color: tuple[int, ...]) -> None:
    rows, columns = np.mgrid[0:HEIGHT, 0:WIDTH]
    amount = np.exp(-((columns - x) ** 2 + (rows - y) ** 2) / (2.0 * radius**2))
    image += amount[:, :, None] * np.array(color, np.float32)


def draw_window(image: np.ndarray, random: np.random.Generator) -> None:
    left, top, width, height = 190, 130, 560, 560
    for row in range(height):
        shade = row / height
        color = (38 + 70 * shade, 52 + 44 * shade, 92 + 20 * shade)
        cv2.line(image, (left, top + row), (left + width, top + row), color)
    for _ in range(70):  # lights of the city
        at = (
            int(random.integers(left, left + width)),
            int(random.integers(top + 300, top + height)),
        )
        color = ((250, 196, 120), (240, 150, 90), (170, 190, 230))[random.integers(3)]
        cv2.circle(image, at, int(random.integers(5, 14)), color, -1, cv2.LINE_AA)
    frame = (196, 178, 158)
    cv2.rectangle(image, (left, top), (left + width, top + height), frame, 22, cv2.LINE_AA)
    box(image, left + width // 2 - 9, top, 18, height, frame)
    box(image, left - 40, top + height, width + 80, 26, frame)


def draw_shelves(image: np.ndarray, random: np.random.Generator) -> None:
    for y in (330, 560):
        x = 1240
        while x < 1660:
            width, height = int(random.integers(20, 44)), int(random.integers(110, 165))
            if random.random() < 0.82:
                box(image, x, y - height, width, height, BOOKS[random.integers(len(BOOKS))])
            x += width + 5
        box(image, 1210, y, 500, 20, (112, 80, 58))


def main() -> None:
    random = np.random.default_rng(7)
    image = np.empty((HEIGHT, WIDTH, 3), np.float32)
    image[:FLOOR] = (124, 106, 98)
    image[FLOOR:] = (86, 62, 48)
    draw_window(image, random)
    draw_shelves(image, random)
    box(image, 1080, 760, 720, 150, (104, 72, 52))
    box(image, 1500, 640, 14, 120, (70, 54, 44))
    cv2.fillPoly(
        image, [np.array([[1440, 650], [1574, 650], [1546, 560], [1468, 560]])], (255, 214, 150)
    )
    for _ in range(26):  # a plant
        tip = (int(random.integers(840, 1050)), int(random.integers(430, 700)))
        cv2.line(image, (945, 830), tip, (70, 98, 72), int(random.integers(14, 26)), cv2.LINE_AA)
    box(image, 895, 800, 100, 110, (170, 118, 88))
    # Out of focus, as behind a person in front of a camera.
    image = cv2.GaussianBlur(image, (0, 0), 14)
    glow(image, 1507, 610, 260, (96, 62, 26))
    glow(image, 470, 420, 330, (6, 12, 26))
    image += random.normal(0.0, 1.2, (HEIGHT, WIDTH, 1))  # no visible steps in the gradients
    TARGET.parent.mkdir(parents=True, exist_ok=True)
    result = np.clip(image[:, :, ::-1], 0.0, 255.0).astype(np.uint8)
    cv2.imwrite(str(TARGET), result, [cv2.IMWRITE_JPEG_QUALITY, 88])


if __name__ == "__main__":
    main()
