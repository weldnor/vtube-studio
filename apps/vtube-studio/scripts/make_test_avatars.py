"""Build the small VRM 1.0 characters of the tests, godot/tests/avatars/*.vrm.

Run from python/: uv run python ../scripts/make_test_avatars.py

`perfect` has all 51 expressions of ARKit ("Perfect Sync") besides a few common ones, `simple` can only
blink with both eyes and open the mouth, and has two expressions of its own. Every expression moves a
shape of its own.
"""

from __future__ import annotations

import json
import struct
from pathlib import Path
from typing import Any

import numpy as np
from vtube_protocol import FACE_MOVEMENTS

TARGET = Path(__file__).parents[1] / "godot" / "tests" / "avatars"

# Name -> parent and the place inside of it, in metres. The character looks along +Z in a T pose.
BONES: dict[str, tuple[str, tuple[float, float, float]]] = {
    "hips": ("", (0, 0.9, 0)),
    "spine": ("hips", (0, 0.1, 0)),
    "chest": ("spine", (0, 0.15, 0)),
    "neck": ("chest", (0, 0.2, 0)),
    "head": ("neck", (0, 0.1, 0)),
    "leftEye": ("head", (0.03, 0.08, 0.08)),
    "rightEye": ("head", (-0.03, 0.08, 0.08)),
}
for side, sign in (("left", 1), ("right", -1)):
    BONES |= {
        f"{side}UpperArm": ("chest", (0.15 * sign, 0.15, 0)),
        f"{side}LowerArm": (f"{side}UpperArm", (0.25 * sign, 0, 0)),
        f"{side}Hand": (f"{side}LowerArm", (0.25 * sign, 0, 0)),
        f"{side}UpperLeg": ("hips", (0.1 * sign, -0.05, 0)),
        f"{side}LowerLeg": (f"{side}UpperLeg", (0, -0.4, 0)),
        f"{side}Foot": (f"{side}LowerLeg", (0, -0.4, 0)),
    }


def sphere(rows: int, columns: int) -> tuple[np.ndarray, np.ndarray]:
    up, around = np.meshgrid(np.linspace(0, np.pi, rows), np.linspace(0, 2 * np.pi, columns))
    normals = np.stack([np.sin(up) * np.sin(around), np.cos(up), np.sin(up) * np.cos(around)], -1)
    index = np.arange(rows * columns).reshape(columns, rows)
    a, b, c, d = index[:-1, :-1], index[:-1, 1:], index[1:, :-1], index[1:, 1:]
    faces = np.concatenate([np.stack([a, c, b], -1), np.stack([b, c, d], -1)]).reshape(-1, 3)
    return normals.reshape(-1, 3).astype(np.float32), faces.astype(np.uint32)


def character(
    presets: dict[str, dict[str, Any]], custom: tuple[str, ...], rows: int = 9, columns: int = 13
) -> bytes:
    """A sphere for a head. The dictionaries of `presets` go into the expressions."""
    normals, faces = sphere(rows, columns)
    positions = normals * np.array([0.09, 0.12, 0.1], np.float32) + np.array(
        [0, 0.08, 0], np.float32
    )
    shapes = [*presets, *custom]
    chunks: list[np.ndarray] = [positions, normals, faces.reshape(-1)]
    chunks += [normals * np.float32(0.01) * (normals[:, 2:] > 0.5)]
    views, accessors, binary = [], [], b""
    for chunk in chunks:
        data = chunk.astype(np.uint32 if chunk.dtype == np.uint32 else np.float32)
        is_index = data.dtype == np.uint32
        views.append({"buffer": 0, "byteOffset": len(binary), "byteLength": data.nbytes})
        accessors.append(
            {"bufferView": len(views) - 1, "componentType": 5125 if is_index else 5126}
            | {"count": len(data), "type": "SCALAR" if is_index else "VEC3"}
            | ({} if is_index else {"min": data.min(0).tolist(), "max": data.max(0).tolist()})
        )
        binary += data.tobytes()

    names = list(BONES)
    nodes: list[dict[str, Any]] = [{"name": n, "translation": BONES[n][1]} for n in names]
    for name, (parent, _) in BONES.items():
        if parent:
            nodes[names.index(parent)].setdefault("children", []).append(names.index(name))
    face = len(nodes)
    nodes.append({"name": "face", "mesh": 0})
    nodes[names.index("head")].setdefault("children", []).append(face)

    def expression(name: str, more: dict[str, Any]) -> dict[str, Any]:
        bind = {"node": face, "index": shapes.index(name), "weight": 1.0}
        return {"isBinary": False, "morphTargetBinds": [bind]} | more

    vrm = {
        "specVersion": "1.0",
        "meta": {"name": "Test", "version": "1", "authors": ["vtube-studio"]}
        | {"licenseUrl": "https://vrm.dev/licenses/1.0/"},
        "humanoid": {"humanBones": {name: {"node": i} for i, name in enumerate(names)}},
        "expressions": {
            "preset": {name: expression(name, more) for name, more in presets.items()},
            "custom": {name: expression(name, {}) for name in custom},
        },
        "lookAt": {"type": "bone"}
        | {
            f"rangeMap{key}": {"inputMaxValue": 90, "outputScale": 10}
            for key in ("HorizontalInner", "HorizontalOuter", "VerticalDown", "VerticalUp")
        },
    }
    primitive = {"attributes": {"POSITION": 0, "NORMAL": 1}, "indices": 2, "material": 0}
    document = {
        "asset": {"version": "2.0", "generator": "make_test_avatars.py"},
        "extensionsUsed": ["VRMC_vrm"],
        "extensions": {"VRMC_vrm": vrm},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": nodes,
        "meshes": [
            {
                "name": "face",
                "primitives": [primitive | {"targets": [{"POSITION": 3}] * len(shapes)}],
                "extras": {"targetNames": [f"shape_{name}" for name in shapes]},
            }
        ],
        "materials": [
            {"name": "skin", "pbrMetallicRoughness": {"baseColorFactor": [1, 0.8, 0.7, 1]}}
        ],
        "buffers": [{"byteLength": len(binary)}],
        "bufferViews": views,
        "accessors": accessors,
    }
    text = json.dumps(document, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    return (
        struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(binary))
        + struct.pack("<I4s", len(text), b"JSON")
        + text
        + struct.pack("<I4s", len(binary), b"BIN\0")
        + binary
    )


def main() -> None:
    TARGET.mkdir(exist_ok=True)
    common: dict[str, dict[str, Any]] = {
        name: {} for name in ("aa", "oh", "blink", "blinkLeft", "blinkRight")
    }
    common |= {"happy": {"overrideBlink": "block"}, "angry": {}}
    files = {
        "perfect": character(common, tuple(FACE_MOVEMENTS)),
        "simple": character({"aa": {}, "blink": {}}, ("Glasses", "Blush")),
    }
    for name, data in files.items():
        (TARGET / f"{name}.vrm").write_bytes(data)
        print(name, len(data))


if __name__ == "__main__":
    main()
