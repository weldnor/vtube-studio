"""Draw godot/assets/particles/snowflake.png, so that the picture has no third-party license.

Run from python/: uv run python ../scripts/make_snowflake.py
"""

from __future__ import annotations

from pathlib import Path

import cv2
import numpy as np

TARGET = Path(__file__).parents[1] / "godot" / "assets" / "particles" / "snowflake.png"
SIZE = 256
SAMPLES = 4  # along each axis of a pixel

# Lines of one of the six rays, and half of their width. The radius of the flake is 1.
LINES = [((0.0, 0.0), (0.88, 0.0)), ((0.36, 0.0), (0.52, 0.26)), ((0.62, 0.0), (0.75, 0.21))]
WIDTH = 0.045
# A soft glow keeps small flakes visible.
GLOW = 0.35


def distance(x: np.ndarray, y: np.ndarray, line: tuple[tuple[float, float], ...]) -> np.ndarray:
    (x0, y0), (x1, y1) = line
    dx, dy = x1 - x0, y1 - y0
    t = np.clip(((x - x0) * dx + (y - y0) * dy) / (dx * dx + dy * dy), 0.0, 1.0)
    return np.hypot(x - x0 - t * dx, y - y0 - t * dy)


def main() -> None:
    count = SIZE * SAMPLES
    axis = (np.arange(count) + 0.5) / count * 2.0 - 1.0
    x, y = np.meshgrid(axis, axis)
    radius = np.hypot(x, y)
    sector = np.pi / 3.0
    angle = np.abs(np.mod(np.arctan2(y, x) + sector / 2.0, sector) - sector / 2.0)
    ray_x, ray_y = radius * np.cos(angle), radius * np.sin(angle)
    crystal = np.minimum.reduce([distance(ray_x, ray_y, line) for line in LINES]) < WIDTH
    alpha = np.maximum(crystal, GLOW * np.clip(1.0 - radius, 0.0, 1.0))
    alpha = alpha.reshape(SIZE, SAMPLES, SIZE, SAMPLES).mean(axis=(1, 3))
    # White also where it is transparent: no dark edges after scaling.
    image = np.full((SIZE, SIZE, 4), 255, np.uint8)
    image[:, :, 3] = np.round(alpha * 255.0)
    TARGET.parent.mkdir(parents=True, exist_ok=True)
    cv2.imwrite(str(TARGET), image)


if __name__ == "__main__":
    main()
