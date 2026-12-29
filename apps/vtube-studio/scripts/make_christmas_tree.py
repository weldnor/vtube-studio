"""Build godot/assets/models/christmas_tree.glb, so that the tree has no third-party license.

Run from python/: uv run python ../scripts/make_christmas_tree.py

Units are metres, +Y is up and +Z looks at the viewer. The origin is on the floor under the
trunk, the tree is 1.5 m high.
"""

from __future__ import annotations

from pathlib import Path

import numpy as np
from make_santa_hat import Mesh, fluff, grid_faces, write_glb

TARGET = Path(__file__).parents[1] / "godot" / "assets" / "models" / "christmas_tree.glb"

# Every tier of branches: height of the tip, height of the hem, radius of the hem.
TIERS = [
    (0.78, 0.17, 0.47),
    (0.96, 0.41, 0.39),
    (1.13, 0.64, 0.31),
    (1.28, 0.86, 0.225),
    (1.42, 1.07, 0.145),
]
BRANCHES = 15
STAR_CENTER = np.array([0.0, 1.45, 0.0])


def ring(rows: int, columns: int) -> tuple[np.ndarray, np.ndarray]:
    """Row numbers from 0 to 1 and angles of a grid that is closed along the columns."""
    along = np.repeat(np.linspace(0, 1, rows), columns)
    return along, np.tile(np.arange(columns) * 2 * np.pi / columns, rows)


def tier(number: int) -> Mesh:
    top, bottom, radius = TIERS[number]
    rows, columns = 21, BRANCHES * 8
    t, a = ring(rows, columns)
    # Down the outer side to the hem, then back under it to the trunk.
    out = np.where(t < 0.7, t / 0.7, 1 - (t - 0.7) / 0.3 * 0.9)
    under = np.clip((t - 0.7) / 0.3, 0, 1)
    turned = a + number * 1.1
    tip = np.abs(np.cos(turned * BRANCHES / 2)) ** 0.7  # 1 on a branch, 0 between branches
    uneven = 1 + 0.06 * np.sin(3 * turned + number) + 0.04 * np.sin(7 * turned)
    size = radius * out * uneven * (1 - 0.30 * out**2 * (1 - tip))
    drop = out**0.85 - 0.10 * out**3 * (1 - tip) - 0.07 * out**6 * tip  # tips look up
    height = top - (top - bottom) * drop + 0.05 * under
    points = np.stack([size * np.cos(a), height, size * np.sin(a)], axis=1)
    axis = points * [0, 1, 0]
    return fluff(points, axis, 0.006, 10 + number), grid_faces(rows, columns)


def trunk() -> Mesh:
    t, a = ring(2, 24)
    points = np.stack([0.045 * np.cos(a), 0.3 * t, 0.045 * np.sin(a)], axis=1)
    return points, grid_faces(2, 24)


def ball(center: np.ndarray, radius: float) -> Mesh:
    rows, columns = 13, 20
    t, a = ring(rows, columns)
    u = 1e-3 + t * (np.pi - 2e-3)
    unit = np.stack([np.sin(u) * np.cos(a), np.cos(u), np.sin(u) * np.sin(a)], axis=1)
    return center + unit * radius, grid_faces(rows, columns)


def balls(kind: int) -> Mesh:
    """Every second ornament, near the hems of the tiers."""
    meshes = []
    for number, (top, bottom, radius) in enumerate(TIERS):
        count = 9 - number
        for i in range(kind, count * 2, 2):
            angle = (i / 2 + 0.37 * number) * 2 * np.pi / count
            out = 0.62 if i % 4 < 2 else 0.88
            size = 0.026 - 0.002 * number
            distance = radius * out + size * 0.35
            height = top - (top - bottom) * out**0.85
            center = [distance * np.cos(angle), height, distance * np.sin(angle)]
            meshes.append(ball(np.array(center), size))
    return joined(meshes)


def star() -> Mesh:
    """Flat facets: no point is shared between the triangles."""
    angle = np.arange(10) * np.pi / 5
    radius = np.where(np.arange(10) % 2 == 0, 0.085, 0.036)
    rim = np.stack([radius * np.sin(angle), radius * np.cos(angle), 0 * angle], axis=1)
    triangles = []
    for i in range(10):
        a, b = rim[i], rim[(i + 1) % 10]
        triangles += [[[0, 0, 0.024], b, a], [[0, 0, -0.024], a, b]]
    points = np.array(triangles, dtype=float).reshape(-1, 3) + STAR_CENTER
    return points, np.arange(len(points)).reshape(-1, 3)


def joined(meshes: list[Mesh]) -> Mesh:
    points, faces, count = [], [], 0
    for mesh_points, mesh_faces in meshes:
        points.append(mesh_points)
        faces.append(mesh_faces + count)
        count += len(mesh_points)
    return np.concatenate(points), np.concatenate(faces)


def main() -> None:
    green, brown = [0.022, 0.13, 0.045, 1.0], [0.11, 0.05, 0.025, 1.0]
    red, gold = [0.62, 0.015, 0.025, 1.0], [0.85, 0.50, 0.08, 1.0]
    parts = [("trunk", trunk(), brown)]
    parts += [("needles", joined([tier(i) for i in range(len(TIERS))]), green)]
    parts += [("red balls", balls(0), red), ("gold balls", balls(1), gold), ("star", star(), gold)]
    TARGET.parent.mkdir(exist_ok=True)
    TARGET.write_bytes(write_glb("ChristmasTree", "make_christmas_tree.py", parts))
    print(f"wrote {TARGET} ({TARGET.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
