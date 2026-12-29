"""Build the poses and animations that the application has, godot/assets/poses/*.vrma.

Run from python/: uv run python ../scripts/make_poses.py

They are VRM animations: turns of bones from the T pose, in the axes of a character who looks along +Z
with the left hand at +X. Everything is described for the left side, the right one is its mirror. The
ways into a motion and out of it are made by the application.
"""

from __future__ import annotations

import json
import struct
from collections.abc import Callable
from pathlib import Path
from typing import Any

import numpy as np

TARGET = Path(__file__).parents[1] / "godot" / "assets" / "poses"
FPS = 15

Turn = np.ndarray  # a quaternion: x, y, z, w
Pose = dict[str, Turn]

# Name -> parent and the place inside of it, in metres.
BONES: dict[str, tuple[str, tuple[float, float, float]]] = {
    "hips": ("", (0, 0.9, 0)),
    "spine": ("hips", (0, 0.1, 0)),
    "chest": ("spine", (0, 0.12, 0)),
    "upperChest": ("chest", (0, 0.12, 0)),
    "neck": ("upperChest", (0, 0.18, 0)),
    "head": ("neck", (0, 0.08, 0)),
}
FINGERS = {"Index": 0.03, "Middle": 0.01, "Ring": -0.01, "Little": -0.03}
for side, sign in (("left", 1), ("right", -1)):
    BONES |= {
        f"{side}Shoulder": ("upperChest", (0.03 * sign, 0.12, 0)),
        f"{side}UpperArm": (f"{side}Shoulder", (0.12 * sign, 0, 0)),
        f"{side}LowerArm": (f"{side}UpperArm", (0.26 * sign, 0, 0)),
        f"{side}Hand": (f"{side}LowerArm", (0.24 * sign, 0, 0)),
        f"{side}ThumbMetacarpal": (f"{side}Hand", (0.03 * sign, 0, 0.02)),
        f"{side}ThumbProximal": (f"{side}ThumbMetacarpal", (0.03 * sign, 0, 0.03)),
        f"{side}ThumbDistal": (f"{side}ThumbProximal", (0.02 * sign, 0, 0.02)),
        f"{side}UpperLeg": ("hips", (0.1 * sign, -0.05, 0)),
        f"{side}LowerLeg": (f"{side}UpperLeg", (0, -0.4, 0)),
        f"{side}Foot": (f"{side}LowerLeg", (0, -0.4, 0)),
    }
    for finger, z in FINGERS.items():
        BONES |= {
            f"{side}{finger}Proximal": (f"{side}Hand", (0.09 * sign, 0, z)),
            f"{side}{finger}Intermediate": (f"{side}{finger}Proximal", (0.035 * sign, 0, 0)),
            f"{side}{finger}Distal": (f"{side}{finger}Intermediate", (0.025 * sign, 0, 0)),
        }


def around(axis: tuple[float, float, float] | np.ndarray, degrees: float) -> Turn:
    axis = np.asarray(axis, float) / np.linalg.norm(axis)
    half = np.radians(degrees) / 2
    return np.array([*(axis * np.sin(half)), np.cos(half)])


def times(a: Turn, b: Turn) -> Turn:
    av, bv = a[:3], b[:3]
    return np.array([*(a[3] * bv + b[3] * av + np.cross(av, bv)), a[3] * b[3] - av @ bv])


def back(a: Turn) -> Turn:
    return a * np.array([-1, -1, -1, 1])


def turn(x: float = 0, y: float = 0, z: float = 0) -> Turn:
    """Degrees: forward, to the left hand, to the right shoulder. The order of Godot: Y, X, Z."""
    about = times(around((0, 1, 0), y), around((1, 0, 0), x))
    return times(about, around((0, 0, 1), z))


def of_matrix(m: np.ndarray) -> Turn:
    values, vectors = np.linalg.eigh(
        np.array(
            [
                [m[0, 0] - m[1, 1] - m[2, 2], 0, 0, 0],
                [m[0, 1] + m[1, 0], m[1, 1] - m[0, 0] - m[2, 2], 0, 0],
                [m[0, 2] + m[2, 0], m[1, 2] + m[2, 1], m[2, 2] - m[0, 0] - m[1, 1], 0],
                [m[2, 1] - m[1, 2], m[0, 2] - m[2, 0], m[1, 0] - m[0, 1], np.trace(m)],
            ]
        )
    )
    found = vectors[:, np.argmax(values)]
    return found if found[3] >= 0 else -found


def unit(v: Any) -> np.ndarray:
    v = np.asarray(v, float)
    return v / np.linalg.norm(v)


def frame(along: np.ndarray, aside: np.ndarray) -> np.ndarray:
    aside = unit(aside - (aside @ along) * along)
    return np.stack([along, aside, np.cross(along, aside)], axis=1)


def arm(at: Any, elbow: Any, fingers: Any, palm: Any) -> Pose:
    """The left arm. `at` is the wrist from the shoulder in lengths of the arm, `elbow` is where the
    elbow looks, `fingers` and `palm` are where the fingers point and the palm looks."""
    upper, lower = 0.52, 0.48
    way = np.asarray(at, float)
    length = min(float(np.linalg.norm(way)), 0.999)
    way = unit(way)
    aside = np.asarray(elbow, float)
    aside = unit(aside - (aside @ way) * way)
    angle = np.arccos(np.clip((upper**2 + length**2 - lower**2) / (2 * upper * length), -1, 1))
    first = way * np.cos(angle) + aside * np.sin(angle)
    second = unit(way * length - first * upper)
    hinge = np.cross(aside, way)
    rest = frame(np.array([1.0, 0, 0]), np.cross([1.0, 0, 0], [0, 0, 1.0]))
    a = of_matrix(frame(first, hinge) @ rest.T)
    b = of_matrix(frame(second, hinge) @ rest.T)
    hand = of_matrix(
        frame(unit(fingers), np.asarray(palm, float))
        @ frame(np.eye(3)[0], np.array([0, -1.0, 0])).T
    )
    # A half of the twist of the hand is made by the forearm.
    bend = times(hand, back(b))
    twist = 2 * np.degrees(np.arctan2(bend[:3] @ second, bend[3]))
    b = times(around(second, ((twist + 180) % 360 - 180) / 2), b)
    return {
        "leftUpperArm": a,
        "leftLowerArm": times(back(a), b),
        "leftHand": times(back(b), hand),
    }


def curl(**bends: float) -> Pose:
    """Fingers of the left hand: 0 is straight, 1 is bent. Those that are not named take `rest`."""
    result: Pose = {}
    for finger in FINGERS:
        bend = bends.get(finger.lower(), bends.get("rest", 0.0))
        for part, degrees in (("Proximal", 80), ("Intermediate", 95), ("Distal", 60)):
            result[f"left{finger}{part}"] = around((0, 0, -1), degrees * bend)
    bend = bends.get("thumb", bends.get("rest", 0.0))
    for part, degrees in (("Metacarpal", 25), ("Proximal", 40), ("Distal", 50)):
        result[f"leftThumb{part}"] = around((0.35, 0.8, -0.5), degrees * bend)
    return result


def mirror(pose: Pose) -> Pose:
    return {
        name.replace("left", "right"): value * np.array([1, -1, -1, 1])
        for name, value in pose.items()
    }


def both(pose: Pose) -> Pose:
    return pose | mirror(pose)


def hanging(open_: float = 0) -> Pose:
    return both({"leftUpperArm": turn(z=-72 + open_), "leftLowerArm": turn(y=-12)} | curl(rest=0.2))


def wave(t: float) -> tuple[Pose, Any]:
    swing = np.sin(2 * np.pi * t / 0.7)
    raised = arm(
        (0.42 + 0.14 * swing, 0.55, 0.25), (0.6, -1, -0.2), (0.35 * swing, 1, 0.1), (0, 0, 1)
    )
    body = {"head": turn(z=5), "upperChest": turn(z=2)}
    return mirror(raised | curl(rest=0.06)) | body, None


def bow(t: float) -> tuple[Pose, Any]:
    down = np.interp(t, [0, 0.7, 1.5, 2.3], [0, 1, 1, 0])
    down = down * down * (3 - 2 * down)
    pose = {
        "hips": turn(x=22 * down),
        "spine": turn(x=14 * down),
        "chest": turn(x=10 * down),
        "neck": turn(x=8 * down),
        "head": turn(x=8 * down),
    }
    # The legs stay as they were.
    pose |= both({"leftUpperLeg": turn(x=-22 * down)})
    pose |= both({"leftUpperArm": turn(x=-30 * down, z=-74), "leftLowerArm": turn(y=-15)})
    return pose, (0, 0, -0.04 * down)


def clap(t: float) -> tuple[Pose, Any]:
    apart = 0.5 - 0.5 * np.cos(2 * np.pi * t / 0.4)
    hands = arm((-0.2 + 0.26 * apart, -0.22, 0.6), (0.7, -1, -0.2), (-0.12, 0.75, 0.6), (-1, 0, 0))
    return both(hands | curl(rest=0.05)) | {"head": turn(x=3 * apart)}, None


def cheer(t: float) -> tuple[Pose, Any]:
    beat = np.sin(2 * np.pi * t / 0.8)
    jump = max(beat, 0.0)
    dip = max(-beat, 0.0)
    arms = arm((0.3, 0.72 + 0.16 * beat, 0.2), (1, -0.4, -0.2), (0.15, 1, 0), (0, 0.1, 1))
    legs = {
        "leftUpperLeg": turn(x=-24 * dip, z=4),
        "leftLowerLeg": turn(x=48 * dip + 10 * jump),
        "leftFoot": turn(x=-24 * dip + 15 * jump),
    }
    pose = both(arms | curl(rest=1.0) | legs) | {"head": turn(x=-6), "chest": turn(x=-4)}
    return pose, (0, 0.09 * jump - 0.085 * dip, 0)


def dance(t: float) -> tuple[Pose, Any]:
    beat = 2 * np.pi * t / 1.6
    sway = np.sin(beat)
    down = 0.5 - 0.5 * np.cos(2 * beat)
    left = arm(
        (0.35, 0.05 + 0.4 * sway, 0.5), (1, -0.8, -0.3), (-0.2, 1, 0.4), (-0.3, 0, 1)
    ) | curl(rest=0.7)
    right = arm(
        (0.35, 0.05 - 0.4 * sway, 0.5), (1, -0.8, -0.3), (-0.2, 1, 0.4), (-0.3, 0, 1)
    ) | curl(rest=0.7)
    bend = 8 + 10 * down
    pose = left | mirror(right)
    pose |= {
        "hips": turn(y=10 * sway, z=-5 * sway),
        "spine": turn(z=5 * sway),
        "chest": turn(y=-6 * sway, z=5 * sway),
        "neck": turn(z=-2 * sway),
        "head": turn(y=-4 * sway, z=-6 * sway),
    }
    for side in ("left", "right"):
        pose[f"{side}UpperLeg"] = turn(x=-bend, z=10 * sway)
        pose[f"{side}LowerLeg"] = turn(x=2 * bend)
        pose[f"{side}Foot"] = turn(x=-bend, z=-5 * sway)
    shift = 1 - np.cos(np.radians(bend))
    return pose, (0.06 * sway, -0.9 * shift, 0)


def sit(_: float) -> tuple[Pose, Any]:
    hands = arm((-0.02, -0.72, 0.45), (0.6, -0.3, -1), (-0.15, -0.3, 1), (0, -1, -0.25))
    legs = {"leftUpperLeg": turn(x=-86, y=6), "leftLowerLeg": turn(x=84), "leftFoot": turn(x=2)}
    return both(hands | curl(rest=0.15) | legs) | {"spine": turn(x=3)}, (0, -0.42, 0)


def hands_on_hips(_: float) -> tuple[Pose, Any]:
    hands = arm((0.03, -0.72, 0.12), (1, 0, -0.35), (-0.75, -0.35, 0.55), (-0.35, -0.8, -0.3))
    return both(hands | curl(rest=0.25)) | {"chest": turn(x=-3)}, None


def victory(_: float) -> tuple[Pose, Any]:
    hand = arm((0.12, 0.2, 0.42), (0.6, -1, 0), (0.12, 1, 0.05), (0, 0, 1))
    hand |= curl(index=0, middle=0, rest=1.0)
    hand["leftIndexProximal"] = turn(y=-9)
    hand["leftMiddleProximal"] = turn(y=9)
    return mirror(hand) | {"head": turn(z=8), "chest": turn(z=2)}, None


# Name -> what makes it, and the length in seconds. A pose has no length.
MOTIONS: dict[str, tuple[Callable[[float], tuple[Pose, Any]], float]] = {
    "wave": (wave, 2.1),
    "bow": (bow, 2.3),
    "clap": (clap, 2.0),
    "cheer": (cheer, 2.4),
    "dance": (dance, 3.2),
    "sit": (sit, 0),
    "hands_on_hips": (hands_on_hips, 0),
    "victory": (victory, 0),
}


def build(make: Callable[[float], tuple[Pose, Any]], length: float) -> bytes:
    moments = np.linspace(0, length, round(length * FPS) + 1).astype(np.float32)
    shots = [make(float(t)) for t in moments]
    binary = b""
    views: list[dict[str, Any]] = []
    accessors: list[dict[str, Any]] = []

    def add(data: np.ndarray, kind: str) -> int:
        nonlocal binary
        data = data.astype(np.float32)
        views.append({"buffer": 0, "byteOffset": len(binary), "byteLength": data.nbytes})
        rows = data.reshape(len(data), -1)
        accessors.append(
            {"bufferView": len(views) - 1, "componentType": 5126, "count": len(data), "type": kind}
            | {"min": rows.min(0).tolist(), "max": rows.max(0).tolist()}
        )
        binary += data.tobytes()
        return len(accessors) - 1

    names = list(BONES)
    nodes: list[dict[str, Any]] = [{"name": n, "translation": BONES[n][1]} for n in names]
    for name, (parent, _) in BONES.items():
        if parent:
            nodes[names.index(parent)].setdefault("children", []).append(names.index(name))

    every = add(moments, "SCALAR")
    once = add(moments[:1], "SCALAR")
    channels: list[dict[str, Any]] = []
    samplers: list[dict[str, Any]] = []

    def move(bone: str, path: str, values: np.ndarray, kind: str) -> None:
        if np.allclose(values, values[0], atol=1e-5):
            values = values[:1]
        moment = every if len(values) == len(moments) else once
        samplers.append({"input": moment, "output": add(values, kind), "interpolation": "LINEAR"})
        target = {"node": names.index(bone), "path": path}
        channels.append({"sampler": len(samplers) - 1, "target": target})

    for bone in shots[0][0]:
        turns = np.stack([pose[bone] for pose, _ in shots])
        for i in range(1, len(turns)):
            if turns[i] @ turns[i - 1] < 0:
                turns[i] *= -1
        move(bone, "rotation", turns, "VEC4")
    if shots[0][1] is not None:
        rest = np.array(BONES["hips"][1])
        move(
            "hips",
            "translation",
            np.stack([rest + rest[1] * np.array(s) for _, s in shots]),
            "VEC3",
        )

    human = {name: {"node": i} for i, name in enumerate(names)}
    about = {"specVersion": "1.0", "humanoid": {"humanBones": human}}
    document = {
        "asset": {"version": "2.0", "generator": "make_poses.py"},
        "extensionsUsed": ["VRMC_vrm_animation"],
        "extensions": {"VRMC_vrm_animation": about},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": nodes,
        "animations": [{"channels": channels, "samplers": samplers}],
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
    for name, (make, length) in MOTIONS.items():
        data = build(make, length)
        (TARGET / f"{name}.vrma").write_bytes(data)
        print(name, len(data))


if __name__ == "__main__":
    main()
