"""Build godot/assets/hats/santa_hat.glb, so that the hat has no third-party license.

Run from python/: uv run python ../scripts/make_santa_hat.py

Units are metres in the space of the head pose: +X to the right in the image, +Y up, +Z out
of the face; the origin is inside the head at the height of the eyes.
"""

from __future__ import annotations

import json
import struct
from pathlib import Path

import numpy as np

TARGET = Path(__file__).parents[1] / "godot" / "assets" / "hats" / "santa_hat.glb"

BRIM_CENTER = np.array([0.0, 0.094, -0.03])
BRIM_RADII = (0.086, 0.100)  # to the sides, to the front and back
BRIM_TUBE = 0.021
TILT = np.radians(4)

Mesh = tuple[np.ndarray, np.ndarray]


def grid_faces(rows: int, columns: int) -> np.ndarray:
    """Triangles of a surface that is closed along the columns."""
    faces = []
    for i in range(rows - 1):
        for j in range(columns):
            a, b = i * columns + j, i * columns + (j + 1) % columns
            faces += [[a, a + columns, b], [b, a + columns, b + columns]]
    return np.array(faces)


def fluff(points: np.ndarray, center: np.ndarray, amount: float, seed: int) -> np.ndarray:
    """Move points away from the center line by smooth random bumps."""
    rng = np.random.default_rng(seed)
    noise = np.zeros(len(points))
    for _ in range(24):
        wave = rng.normal(size=3) * 260
        noise += np.sin(points @ wave + rng.uniform(0, 2 * np.pi))
    direction = points - center
    direction /= np.linalg.norm(direction, axis=1, keepdims=True) + 1e-9
    return points + direction * (noise * amount / 24**0.5)[:, None]


def tilt(points: np.ndarray) -> np.ndarray:
    c, s = np.cos(TILT), np.sin(TILT)
    return points @ np.array([[1, 0, 0], [0, c, -s], [0, s, c]]).T + BRIM_CENTER


def brim() -> Mesh:
    rows, columns = 177, 24
    # All around the head: the plane of the person hides the far side.
    u = np.repeat(np.linspace(-np.pi, np.pi, rows), columns)
    v = np.tile(np.arange(columns) * 2 * np.pi / columns, rows)
    line = np.stack([BRIM_RADII[0] * np.sin(u), 0 * u, BRIM_RADII[1] * np.cos(u)], axis=1)
    out = np.stack([np.sin(u), 0 * u, np.cos(u)], axis=1)
    height = np.outer(np.sin(v) * BRIM_TUBE * 1.25, [0, 1, 0])
    points = line + out * (np.cos(v) * BRIM_TUBE)[:, None] + height
    return tilt(fluff(points, line, 0.0012, 1)), grid_faces(rows, columns)[:, ::-1]


def spine(t: np.ndarray) -> np.ndarray:
    """Center line of the cone: up, then hanging down to one side."""
    x = 0.15 * np.clip(t - 0.3, 0, None) ** 1.6 / 0.7**1.6
    y = 0.165 * np.sin(np.clip(t * 1.25, 0, 1.25) * np.pi / 2)
    return np.stack([x, y, -0.03 * t], axis=1)


def cone() -> tuple[Mesh, np.ndarray]:
    rows, columns = 48, 48
    t = np.linspace(0, 1, rows)
    line = spine(t)
    tangent = np.gradient(line, axis=0)
    tangent /= np.linalg.norm(tangent, axis=1, keepdims=True)
    points = []
    for i in range(rows):
        side = np.cross(tangent[i], [0, 0, 1.0])
        side /= np.linalg.norm(side)
        front = np.cross(side, tangent[i])
        a = np.arange(columns) * 2 * np.pi / columns
        size = (1 - t[i]) ** 0.75 * 0.98 + 0.06 * t[i]
        size *= 1 + 0.03 * np.sin(5 * a + 9 * t[i]) * t[i]  # folds
        points.append(
            line[i]
            + np.outer(np.cos(a) * size * BRIM_RADII[0], side)
            + np.outer(np.sin(a) * size * BRIM_RADII[1], front)
        )
    return (tilt(np.concatenate(points)), grid_faces(rows, columns)), tilt(line[-1:])[0]


def pompom(center: np.ndarray) -> Mesh:
    rows, columns, radius = 24, 32, 0.027
    u = np.repeat(np.linspace(1e-3, np.pi - 1e-3, rows), columns)
    v = np.tile(np.arange(columns) * 2 * np.pi / columns, rows)
    unit = np.stack([np.sin(u) * np.cos(v), np.cos(u), np.sin(u) * np.sin(v)], axis=1)
    return fluff(center + unit * radius, center, 0.0014, 2), grid_faces(rows, columns)


def outward(mesh: Mesh) -> Mesh:
    """Fix the winding when the average face looks inwards."""
    points, faces = mesh
    a, b, c = (points[faces[:, i]] for i in range(3))
    volume = np.einsum("ij,ij->i", a, np.cross(b, c)).sum()
    return points, faces if volume > 0 else faces[:, ::-1]


def normals(points: np.ndarray, faces: np.ndarray) -> np.ndarray:
    a, b, c = (points[faces[:, i]] for i in range(3))
    face = np.cross(b - a, c - a)
    result = np.zeros_like(points)
    for i in range(3):
        np.add.at(result, faces[:, i], face)
    return result / (np.linalg.norm(result, axis=1, keepdims=True) + 1e-12)


def write_glb(name: str, script: str, parts: list[tuple[str, Mesh, list[float]]]) -> bytes:
    binary = b""
    views, accessors, primitives, materials = [], [], [], []

    def add(data: np.ndarray, target: int, component: int, kind: str) -> int:
        nonlocal binary
        raw = data.tobytes()
        views.append(
            {"buffer": 0, "byteOffset": len(binary), "byteLength": len(raw), "target": target}
        )
        accessor = {
            "bufferView": len(views) - 1,
            "componentType": component,
            "count": len(data),
            "type": kind,
        }
        if kind == "VEC3":
            accessor |= {"min": data.min(0).tolist(), "max": data.max(0).tolist()}
        accessors.append(accessor)
        binary += raw + b"\0" * (-len(raw) % 4)
        return len(accessors) - 1

    for material, mesh, color in parts:
        points, faces = outward(mesh)
        materials.append(
            {
                "name": material,
                "pbrMetallicRoughness": {
                    "baseColorFactor": color,
                    "metallicFactor": 0,
                    "roughnessFactor": 0.9,
                },
            }
        )
        primitives.append(
            {
                "attributes": {
                    "POSITION": add(points.astype("<f4"), 34962, 5126, "VEC3"),
                    "NORMAL": add(normals(points, faces).astype("<f4"), 34962, 5126, "VEC3"),
                },
                "indices": add(faces.astype("<u4").reshape(-1), 34963, 5125, "SCALAR"),
                "material": len(materials) - 1,
            }
        )
    document = {
        "asset": {"version": "2.0", "generator": f"vtube-studio {script}"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"mesh": 0, "name": name}],
        "meshes": [{"primitives": primitives}],
        "materials": materials,
        "accessors": accessors,
        "bufferViews": views,
        "buffers": [{"byteLength": len(binary)}],
    }
    text = json.dumps(document, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    size = 12 + 8 + len(text) + 8 + len(binary)
    return (
        struct.pack("<4sII", b"glTF", 2, size)
        + struct.pack("<I4s", len(text), b"JSON")
        + text
        + struct.pack("<I4s", len(binary), b"BIN\0")
        + binary
    )


def main() -> None:
    body, tip = cone()
    white, red = [0.93, 0.93, 0.95, 1.0], [0.62, 0.015, 0.025, 1.0]
    TARGET.write_bytes(
        write_glb(
            "SantaHat",
            "make_santa_hat.py",
            [("fur", brim(), white), ("felt", body, red), ("pompom", pompom(tip), white)],
        )
    )
    print(f"wrote {TARGET} ({TARGET.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
