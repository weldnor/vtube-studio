"""Build godot/assets/hats/santa_beard.glb, so that the beard has no third-party license.

Run from python/: uv run python ../scripts/make_santa_beard.py

The space is the same as in make_santa_hat.py. The lines below are in centimetres and follow
the canonical face of MediaPipe: the lower lip ends at y = -5.4, the chin is at y = -9.4.
"""

from __future__ import annotations

from pathlib import Path

import numpy as np
from make_santa_hat import Mesh, grid_faces, write_glb

TARGET = Path(__file__).parents[1] / "godot" / "assets" / "hats" / "santa_beard.glb"

# From the middle of the face to the ear: the edge on the skin, the bulge and the free end.
TOP = [
    [0, -5.9, 5.3],
    [1.6, -5.8, 5.0],
    [3.1, -4.9, 4.2],
    [4.6, -3.6, 3.4],
    [6.3, -2.2, 1.2],
    [7.4, 0.2, -1.4],
]
BULGE = [
    [0, -10.5, 7.4],
    [2.2, -10.3, 6.9],
    [4.4, -9.2, 5.6],
    [6.3, -7.3, 3.6],
    [7.6, -4.6, 1.0],
    [7.7, -0.6, -1.3],
]
END = [
    [0, -18.0, 5.6],
    [1.9, -17.0, 5.4],
    [3.9, -14.6, 4.6],
    [5.9, -11.2, 2.8],
    [7.4, -6.8, 0.4],
    [7.7, -1.5, -1.6],
]
THICKNESS = [1.3, 1.3, 1.2, 1.0, 0.7, 0.3]

# One half of the moustache, from under the nose to the tip beside the mouth.
MOUSTACHE = [
    [0.1, -2.9, 6.5],
    [1.5, -3.0, 6.6],
    [3.0, -3.9, 5.9],
    [4.3, -5.3, 5.0],
    [5.3, -6.2, 4.2],
]
MOUSTACHE_RADIUS = [0.75, 1.05, 1.0, 0.65, 0.06]


def curve(points: list, t: np.ndarray) -> np.ndarray:
    """A smooth line through the points (Catmull-Rom), t from 0 to 1."""
    p = np.array(points, dtype=float).reshape(len(points), -1)
    p = np.concatenate([2 * p[:1] - p[1:2], p, 2 * p[-1:] - p[-2:-1]])
    position = t * (len(points) - 1)
    i = np.minimum(position.astype(int), len(points) - 2)
    f = (position - i)[:, None]
    a, b, c, d = p[i], p[i + 1], p[i + 2], p[i + 3]
    return b + f / 2 * (c - a + f * (2 * a - 5 * b + 4 * c - d + f * (3 * (b - c) + d - a)))


def mirrored(points: list, u: np.ndarray) -> np.ndarray:
    """The same line on both sides of the face, u from -1 to 1. Smooth in the middle."""
    half = np.array(points, dtype=float)
    return curve([*(half[:0:-1] * [-1, 1, 1]), *half], (u + 1) / 2)


def locks(across: np.ndarray, along: np.ndarray, seed: int) -> np.ndarray:
    """Wavy strands that run along the hair, about -1 to 1."""
    rng = np.random.default_rng(seed)
    result = np.zeros(np.broadcast(across, along).shape)
    for frequency, weight in [(9, 0.45), (17, 0.35), (31, 0.2)]:
        phase, bend = rng.uniform(0, 2 * np.pi, 2)
        wave = 0.9 * np.sin(5 * along + bend + 3 * across)
        # Sharp grooves between round strands.
        strand = np.abs(np.sin(frequency * across + phase + wave))
        result += weight * (2 * strand - 1)
    return result


def beard() -> Mesh:
    rows, columns = 241, 64
    u = np.linspace(-1, 1, rows)
    top, bulge, end = (mirrored(line, u) for line in (TOP, BULGE, END))
    thickness = curve([*THICKNESS[:0:-1], *THICKNESS], (u + 1) / 2)[:, 0]
    # Locks of different length at the free end.
    end = end + (end - bulge) * (0.16 * locks(u, np.zeros(1), 3))[:, None]

    angle = np.arange(columns) * 2 * np.pi / columns
    v = ((1 - np.cos(angle)) / 2)[None, :, None]
    # The line passes through the bulge at v = 0.5.
    control = 2 * bulge - (top + end) / 2
    line = (1 - v) ** 2 * top[:, None] + 2 * v * (1 - v) * control[:, None] + v**2 * end[:, None]
    down = np.gradient(line[:, : columns // 2 + 1], axis=1)
    down = np.concatenate([down, down[:, columns // 2 - 1 : 0 : -1]], axis=1)
    side = np.gradient(line, axis=0)
    out = np.cross(down, side)
    out /= np.linalg.norm(out, axis=2, keepdims=True) + 1e-9
    out[:, [0, columns // 2]] = 0  # the edges, where the direction is not defined
    size = thickness[:, None] * np.sin(angle)
    strands = 0.30 * locks(u[:, None], v[:, :, 0], 4) * np.abs(np.sin(angle))
    strands *= np.clip(thickness[:, None], 0, 1)
    points = line + out * (size + strands * (np.sin(angle) > 0))[:, :, None]
    points[[0, -1]] = points[[0, -1]].mean(axis=1, keepdims=True)  # close the ends
    return points.reshape(-1, 3) / 100, grid_faces(rows, columns)


def moustache(side: int) -> Mesh:
    rows, columns = 64, 56
    t = np.linspace(0, 1, rows) ** 1.5  # denser at the round end
    line = curve(MOUSTACHE, t)
    radius = curve(MOUSTACHE_RADIUS, t)[:, 0]
    radius *= np.sqrt(np.clip(1 - (1 - t / 0.15).clip(0) ** 2, 1e-6, 1))  # a round inner end
    radius[-1] = 1e-3
    tangent = np.gradient(line, axis=0)
    tangent /= np.linalg.norm(tangent, axis=1, keepdims=True)
    up = np.cross([0, 0, 1.0], tangent)
    up /= np.linalg.norm(up, axis=1, keepdims=True)
    front = np.cross(tangent, up)
    a = np.arange(columns) * 2 * np.pi / columns
    # Whole numbers of strands around, twisted along the hair.
    twist = a + 1.6 * t[:, None]
    strands = 0.6 * np.abs(np.sin(4 * twist)) + 0.4 * np.abs(np.sin(7 * twist + 1))
    size = radius[:, None] * (0.86 + 0.24 * strands)
    points = (
        line[:, None]
        + (np.cos(a) * size)[:, :, None] * up[:, None]
        + (np.sin(a) * size * 0.8)[:, :, None] * front[:, None]
    )
    return points.reshape(-1, 3) * [side, 1, 1] / 100, grid_faces(rows, columns)


def main() -> None:
    # Darker than the fur of the hat: the beard faces the light, and white would hide the strands.
    white = [0.66, 0.66, 0.69, 1.0]
    parts = [("beard", beard(), white)]
    parts += [("moustache", moustache(side), white) for side in (-1, 1)]
    TARGET.write_bytes(write_glb("SantaBeard", "make_santa_beard.py", parts))
    print(f"wrote {TARGET} ({TARGET.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
