"""Hands of the user: where they are, how the fingers are bent and which gesture they show."""

from __future__ import annotations

import logging
import math
import time
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass
from itertools import permutations

import cv2
import numpy as np
from mediapipe.tasks import python as tasks
from mediapipe.tasks.python import vision
from vtube_protocol import HAND_NUMBERS, HAND_SIDES, PacketType, pack_hands

from . import models
from .analysis import Clock, Packets, mp_image, shrink
from .cameras import Frame
from .smoothing import Array, OneEuroFilter, PalmSmoother

log = logging.getLogger("vtube.tracker")

# The same as in the face model, so that hands and the head share one space.
FOV_DEGREES = 63.0
# A hand that comes back after a longer gap is smoothed from the start.
MEMORY_S = 0.3
# A side is remembered for so long after the hand was seen, as long as the application holds a lost hand.
SIDE_MEMORY_S = 0.5
# A new hand must stay for so long: what the model imagines is usually gone in the next frame.
CONFIRM_S = 0.06
# The model must insist for so long that a visible hand has the other side.
WRONG_SIDE_S = 0.5
# It is often wrong about the side of a blurred hand, so only a slower one counts, in heights of the
# frame per second.
CALM_SPEED = 0.5
SURE_SCORE = 0.8
# Centres of two hands that are closer, in lengths of the palm, are one hand that was found twice.
# When both hands were just seen, they may really touch each other.
SAME_HAND, SAME_HAND_OF_TWO = 0.8, 0.3
# A hand does not move further between two frames, in heights of the frame.
MAX_JUMP = 0.35
# A fast hand is blurred and gets lost for a moment. During such a gap it moves on, in heights per second.
SHORT_GAP_S = 0.2
GAP_SPEED = 2.5
# The price of a side without a hand, more than any allowed movement.
NOBODY = 10.0
# Outside of these limits the place cannot be right.
MIN_DISTANCE_M, MAX_DISTANCE_M = 0.1, 3.0
MAX_ERROR = 0.05  # of the projection, in heights of the frame

WRIST, THUMB_TIP, INDEX_TIP = 0, 4, 8
INDEX_BASE, MIDDLE_BASE, PINKY_BASE = 5, 9, 17
PALM = (0, 5, 9, 13, 17)
FINGERS: Mapping[str, tuple[int, int, int, int]] = {
    "thumb": (1, 2, 3, 4),
    "index": (5, 6, 7, 8),
    "middle": (9, 10, 11, 12),
    "ring": (13, 14, 15, 16),
    "pinky": (17, 18, 19, 20),
}
# The sum of the angles between the bones of a finger, in degrees: straight and bent.
FINGER_BEND = (30.0, 130.0)
THUMB_BEND = (35.0, 90.0)
# Between the tips of the thumb and the index finger, in lengths of the palm: apart and together.
PINCH_GAP = (0.7, 0.25)
# Name in the model -> name in the packet. The other gestures of the model are not used.
GESTURES: Mapping[str, str] = {
    "Open_Palm": "palm",
    "Pointing_Up": "point",
    "Victory": "victory",
    "Thumb_Up": "thumb_up",
    "Thumb_Down": "thumb_down",
}


@dataclass(frozen=True, slots=True)
class Detection:
    """A hand as the model sees it."""

    side: str  # "left" or "right", as the model calls it
    score: float  # of the side
    image: Array  # 21x2, in heights of the frame
    world: Array  # 21x3, metres from the centre of the hand: X right, Y down, Z away
    gesture: str
    gesture_score: float

    @property
    def centre(self) -> Array:
        return np.asarray(self.image[list(PALM)].mean(axis=0), dtype=np.float64)

    @property
    def size(self) -> float:
        """The longest side of the palm in the picture: a palm seen edge-on keeps one of them."""
        length = np.linalg.norm(self.image[MIDDLE_BASE] - self.image[WRIST])
        width = np.linalg.norm(self.image[INDEX_BASE] - self.image[PINKY_BASE])
        return float(max(length, width))


def _other(side: str) -> str:
    return next(other for other in HAND_SIDES if other != side)


def _ramp(value: float, limits: tuple[float, float]) -> float:
    low, high = limits
    return min(max((value - low) / (high - low), 0.0), 1.0)


def _unit(vector: Array) -> Array:
    return np.asarray(vector / max(float(np.linalg.norm(vector)), 1e-9), dtype=np.float64)


def _angle(a: Array, b: Array) -> float:
    return math.degrees(math.acos(min(max(float(_unit(a) @ _unit(b)), -1.0), 1.0)))


def palm_axes(world: Array, side: str) -> Array:
    """Columns X, Y, Z: Y goes to the fingers, Z out of the palm, for both hands."""
    up = _unit(world[MIDDLE_BASE] - world[WRIST])
    index, pinky = world[INDEX_BASE] - world[WRIST], world[PINKY_BASE] - world[WRIST]
    out = np.cross(index, pinky) if side == "right" else np.cross(pinky, index)
    out = _unit(out - (out @ up) * up)
    return np.column_stack([np.cross(up, out), up, out])


def hand_place(world: Array, image: Array, aspect: float, side: str) -> Array | None:
    """The 4x4 matrix of the palm in front of the camera in centimetres, with Y up and Z to the
    viewer, or None when the points do not fit any believable place.

    `image` has points in heights of the frame, `aspect` is its width in the same units.
    """
    focal = 0.5 / math.tan(math.radians(FOV_DEGREES) / 2.0)
    camera = np.array([[focal, 0.0, aspect / 2.0], [0.0, focal, 0.5], [0.0, 0.0, 1.0]])
    # The points in metres are turned as the camera sees them, so the search starts from there. That
    # also keeps it from the mirrored solution, which a flat hand has too.
    centre = image.mean(axis=0)
    spread = float(np.linalg.norm(image - centre))
    if spread < 1e-6:
        return None
    flat = world[:, :2] - world[:, :2].mean(axis=0)
    distance = focal * float(np.linalg.norm(flat)) / spread
    start = np.array(
        [
            (centre[0] - camera[0, 2]) / focal * distance,
            (centre[1] - camera[1, 2]) / focal * distance,
            distance,
        ]
    )
    solved, turn, shift = cv2.solvePnP(
        world,
        image,
        camera,
        None,
        np.zeros((3, 1)),
        start.reshape(3, 1),
        useExtrinsicGuess=True,
        flags=cv2.SOLVEPNP_ITERATIVE,
    )
    if not solved:
        return None
    projected = cv2.projectPoints(world, turn, shift, camera, None)[0][:, 0]
    error = float(np.linalg.norm(projected - image, axis=1).mean())
    rotation = cv2.Rodrigues(turn)[0]
    position = rotation @ world[list(PALM)].mean(axis=0) + shift[:, 0]
    # Written so that a solution that is not a number does not pass either.
    if not (error <= MAX_ERROR and MIN_DISTANCE_M <= position[2] <= MAX_DISTANCE_M):
        return None
    flip = np.diag([1.0, -1.0, -1.0])  # from the axes of OpenCV
    result = np.eye(4)
    result[:3, :3] = flip @ rotation @ palm_axes(world, side)
    result[:3, 3] = flip @ position * 100.0
    return result


def hand_numbers(hand: Detection) -> Array:
    """The values of `HAND_NUMBERS`."""
    world = hand.world
    values = dict.fromkeys(HAND_NUMBERS, 0.0)
    for name, (a, b, c, d) in FINGERS.items():
        first, second, third = world[b] - world[a], world[c] - world[b], world[d] - world[c]
        bend = _angle(first, second) + _angle(second, third)
        values[name] = _ramp(bend, THUMB_BEND if name == "thumb" else FINGER_BEND)
    palm = float(np.linalg.norm(world[MIDDLE_BASE] - world[WRIST]))
    gap = float(np.linalg.norm(world[THUMB_TIP] - world[INDEX_TIP])) / max(palm, 1e-6)
    values["pinch"] = _ramp(gap, PINCH_GAP)
    if hand.gesture in GESTURES:
        values[GESTURES[hand.gesture]] = min(max(hand.gesture_score, 0.0), 1.0)
    return np.array([values[name] for name in HAND_NUMBERS], dtype=np.float64)


@dataclass(slots=True)
class Track:
    """What is known about the hand of one side."""

    centre: Array
    seen_at: float
    since: float
    is_confirmed: bool = False
    wrong_for: float = 0.0  # seconds in which the model called it the other hand


class SideKeeper:
    """Decides which hand is the left one. A visible hand keeps its side when the model errs for a
    moment, but not when it insists. Leaves out hands that are not there."""

    def __init__(self) -> None:
        self._seen: dict[str, Track] = {}
        # Whether hands have just changed their sides.
        self.has_switched = False

    def __call__(self, hands: Sequence[Detection], time_s: float) -> dict[str, Detection]:
        self._seen = {
            side: track
            for side, track in self._seen.items()
            if 0 <= time_s - track.seen_at < SIDE_MEMORY_S
        }
        hands = self._without_twins(hands)
        result = self._match(hands, time_s)
        rest = [hand for hand in hands if all(hand is not other for other in result.values())]
        for hand in sorted(rest, key=lambda it: it.score, reverse=True):
            if hand.side not in result:
                result[hand.side] = hand
            elif self._seen:
                # The place has told whose name this is, so it must be the other hand.
                result.setdefault(_other(hand.side), hand)
        for side in HAND_SIDES:
            if side in result:
                self._update(side, result[side], time_s)
            elif side in self._seen and not self._seen[side].is_confirmed:
                del self._seen[side]
        result = self._correct(result)
        return {side: hand for side, hand in result.items() if self._seen[side].is_confirmed}

    def _without_twins(self, hands: Sequence[Detection]) -> Sequence[Detection]:
        if len(hands) < 2:
            return hands
        a, b = hands[:2]
        both = all(side in self._seen and self._seen[side].is_confirmed for side in HAND_SIDES)
        limit = SAME_HAND_OF_TWO if both else SAME_HAND
        if np.linalg.norm(a.centre - b.centre) >= limit * max(a.size, b.size):
            return hands
        return [a if a.score >= b.score else b]

    def _update(self, side: str, hand: Detection, time_s: float) -> None:
        track = self._seen.get(side)
        if track is None:
            self._seen[side] = Track(hand.centre, time_s, time_s)
            return
        dt = time_s - track.seen_at
        speed = float(np.linalg.norm(hand.centre - track.centre)) / max(dt, 1e-6)
        if hand.side == side:
            track.wrong_for = 0.0
        elif speed < CALM_SPEED and hand.score >= SURE_SCORE:
            track.wrong_for += min(dt, 0.1)  # a gap says nothing
        track.centre, track.seen_at = hand.centre, time_s
        track.is_confirmed = track.is_confirmed or time_s - track.since >= CONFIRM_S

    def _correct(self, hands: dict[str, Detection]) -> dict[str, Detection]:
        """Change the sides that the model has called wrong for long, of two hands only together."""
        self.has_switched = bool(hands) and all(
            self._seen[side].wrong_for >= WRONG_SIDE_S for side in hands
        )
        if not self.has_switched:
            return hands
        for side in hands:
            self._seen[side].wrong_for = 0.0
        self._seen = {_other(side): self._seen[side] for side in hands}
        return {_other(side): hand for side, hand in hands.items()}

    def _match(self, hands: Sequence[Detection], time_s: float) -> dict[str, Detection]:
        """Hands near the places where they were, so that all of them together move the least."""
        sides = list(self._seen)
        best: dict[str, Detection] = {}
        best_cost = math.inf
        # None stands for a side that nobody takes.
        for choice in set(permutations([*range(len(hands)), *[None] * len(sides)], len(sides))):
            found: dict[str, Detection] = {}
            cost = 0.0
            for side, index in zip(sides, choice, strict=True):
                if index is None:
                    cost += NOBODY
                else:
                    gap = time_s - self._seen[side].seen_at
                    limit = MAX_JUMP + (GAP_SPEED * gap if gap < SHORT_GAP_S else 0.0)
                    jump = float(np.linalg.norm(hands[index].centre - self._seen[side].centre))
                    found[side] = hands[index]
                    cost += jump if jump <= limit else math.inf
            if cost < best_cost:
                best, best_cost = found, cost
        return best


class HandSmoother:
    """The place and the numbers of one hand over time."""

    MIN_CUTOFF, BETA = 0.5, 2.5

    def __init__(self, strength: float) -> None:
        self._strength = strength
        self._time = -math.inf
        self._reset()

    def _reset(self) -> None:
        self._place = PalmSmoother(self._strength)
        self._numbers = OneEuroFilter(self.MIN_CUTOFF, self.BETA, separate=True)

    def restart(self) -> None:
        """The next values come through as they are."""
        self._time = -math.inf

    def set_strength(self, strength: float) -> None:
        if strength != self._strength:
            self._strength = strength
            self._place.set_strength(strength)

    def __call__(self, place: Array, numbers: Array, time_s: float) -> tuple[Array, Array]:
        dt = time_s - self._time
        self._time = time_s
        if not 0 < dt < MEMORY_S:
            self._reset()  # a hand that comes back does not fly from its old place
            dt = 1.0
        smooth = np.clip(self._numbers(numbers, dt), 0.0, 1.0)
        return self._place(place, time_s), smooth


class HandAnalyzer:
    """Up to two hands with their gestures."""

    def __init__(self, smoothing: Callable[[], float] = lambda: 0.5) -> None:
        """`smoothing` is asked for every frame: the strength changes without a restart."""
        self._smoothing = smoothing
        self._clock = Clock()
        self._sides = SideKeeper()
        self._smoothers = {side: HandSmoother(smoothing()) for side in HAND_SIDES}
        self._logged_at = 0.0
        self._recognizer = vision.GestureRecognizer.create_from_options(
            vision.GestureRecognizerOptions(
                base_options=tasks.BaseOptions(
                    model_asset_buffer=models.fetch(models.GESTURE_RECOGNIZER)
                ),
                running_mode=vision.RunningMode.VIDEO,
                num_hands=2,
            )
        )

    def detect(self, frame: Frame, timestamp_us: int) -> list[Detection]:
        frame = shrink(frame)
        height, width = frame.shape[:2]
        result = self._recognizer.recognize_for_video(mp_image(frame), self._clock(timestamp_us))
        hands = []
        for gestures, sides, points, world in zip(
            result.gestures,
            result.handedness,
            result.hand_landmarks,
            result.hand_world_landmarks,
            strict=True,
        ):
            hands.append(
                Detection(
                    # The model calls left what is left for the person.
                    side=sides[0].category_name.lower(),
                    score=sides[0].score,
                    image=np.array([[p.x * width / height, p.y] for p in points], dtype=np.float64),
                    world=np.array([[p.x, p.y, p.z] for p in world], dtype=np.float64),
                    gesture=gestures[0].category_name if gestures else "",
                    gesture_score=gestures[0].score if gestures else 0.0,
                )
            )
        return hands

    def hands(self, frame: Frame, timestamp_us: int) -> dict[str, tuple[Array, Array]]:
        """Side -> the smoothed place and `HAND_NUMBERS`, only for the hands that are found."""
        time_s = timestamp_us / 1e6
        aspect = frame.shape[1] / frame.shape[0]
        strength = self._smoothing()
        result = {}
        found = self._sides(self.detect(frame, timestamp_us), time_s)
        if self._sides.has_switched:
            for smoother in self._smoothers.values():
                smoother.restart()
        for side, hand in found.items():
            place = hand_place(hand.world, hand.image, aspect, side)
            if place is not None:
                self._smoothers[side].set_strength(strength)
                result[side] = self._smoothers[side](place, hand_numbers(hand), time_s)
        return result

    def process(self, frame: Frame, frame_id: int, timestamp_us: int) -> Packets:
        found = self.hands(frame, timestamp_us)
        if time.monotonic() - self._logged_at >= 1.0:
            self._logged_at = time.monotonic()
            log.info("hands: found=%s", ",".join(sorted(found)) or "none")
        packed = [
            (found[side][0].flatten(order="F").tolist(), found[side][1].tolist())
            if side in found
            else None
            for side in HAND_SIDES
        ]
        return {PacketType.HANDS: pack_hands(frame_id, timestamp_us, packed[0], packed[1])}

    def close(self) -> None:
        self._recognizer.close()
