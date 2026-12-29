"""Smoothing over time: One Euro filters for the head and the face, and one for the person mask."""

from __future__ import annotations

import math
from collections.abc import Sequence

import cv2
import numpy as np
import numpy.typing as npt

Array = npt.NDArray[np.float64]
Mask = npt.NDArray[np.float32]


class OneEuroFilter:
    """Smooths slow motion strongly and fast motion weakly (Casiez et al., 2012).

    All numbers of a value share one speed, unless `separate` is set: then each of them has its
    own, and `min_cutoff` and `beta` may be arrays.
    """

    def __init__(
        self,
        min_cutoff: float | Array,
        beta: float | Array,
        d_cutoff: float = 1.0,
        *,
        separate: bool = False,
    ) -> None:
        self.min_cutoff = min_cutoff
        self.beta = beta
        self.d_cutoff = d_cutoff
        self.separate = separate
        self._value: Array | None = None
        self._speed: Array | None = None

    @staticmethod
    def _alpha(cutoff: float | Array, dt: float) -> float | Array:
        return 1.0 / (1.0 + 1.0 / (2.0 * math.pi * cutoff * dt))

    def __call__(self, value: Array, dt: float) -> Array:
        if self._value is None or self._speed is None:
            self._value, self._speed = value, np.zeros_like(value)
            return value
        a = self._alpha(self.d_cutoff, dt)
        self._speed = a * (value - self._value) / dt + (1 - a) * self._speed
        speed = np.abs(self._speed) if self.separate else float(np.linalg.norm(self._speed))
        cutoff = self.min_cutoff + self.beta * speed
        a = self._alpha(cutoff, dt)
        self._value = a * value + (1 - a) * self._value
        return self._value


def matrix_to_quaternion(m: Array) -> Array:
    """Quaternion (w, x, y, z) of a 3x3 rotation matrix."""
    # The eigenvector form is stable for every rotation angle.
    k = np.array(
        [
            [m[0, 0] - m[1, 1] - m[2, 2], 0, 0, 0],
            [m[0, 1] + m[1, 0], m[1, 1] - m[0, 0] - m[2, 2], 0, 0],
            [m[0, 2] + m[2, 0], m[1, 2] + m[2, 1], m[2, 2] - m[0, 0] - m[1, 1], 0],
            [m[2, 1] - m[1, 2], m[0, 2] - m[2, 0], m[1, 0] - m[0, 1], m.trace()],
        ]
    )
    x, y, z, w = np.linalg.eigh(k)[1][:, -1]
    return np.array([w, x, y, z])


def quaternion_to_matrix(q: Array) -> Array:
    w, x, y, z = q
    return np.array(
        [
            [1 - 2 * (y * y + z * z), 2 * (x * y - w * z), 2 * (x * z + w * y)],
            [2 * (x * y + w * z), 1 - 2 * (x * x + z * z), 2 * (y * z - w * x)],
            [2 * (x * z - w * y), 2 * (y * z + w * x), 1 - 2 * (x * x + y * y)],
        ]
    )


class PoseSmoother:
    """Smooths a 4x4 pose; `strength` is 0 (off) to 1 (strongest)."""

    RESET_AFTER_S = 0.5
    POSITION_BETA = 0.15  # centimetres
    ROTATION_BETA = 3.0  # quaternion components

    def __init__(self, strength: float) -> None:
        self._time: float | None = None
        self.set_strength(strength)

    def set_strength(self, strength: float) -> None:
        self.strength = min(max(strength, 0.0), 1.0)
        self._reset()

    def _reset(self) -> None:
        cutoff = 4.0 * (1.0 - self.strength) ** 2 + 0.2
        self._position = OneEuroFilter(cutoff, self.POSITION_BETA)
        self._rotation = OneEuroFilter(cutoff, self.ROTATION_BETA)
        self._last_q: Array | None = None

    def _move(self, position: Array, dt: float) -> Array:
        return self._position(position, dt)

    def __call__(self, matrix: Array, time_s: float) -> Array:
        if self.strength == 0.0:
            return matrix
        if self._time is None or not 0 < time_s - self._time < self.RESET_AFTER_S:
            self._reset()
            dt = 1.0
        else:
            dt = time_s - self._time
        self._time = time_s

        scale = np.cbrt(np.linalg.det(matrix[:3, :3]))
        q = matrix_to_quaternion(matrix[:3, :3] / scale)
        if self._last_q is not None and np.dot(q, self._last_q) < 0:
            q = -q  # q and -q are the same rotation
        q = self._rotation(q, dt)
        q = q / np.linalg.norm(q)
        self._last_q = q

        result = np.eye(4)
        result[:3, :3] = quaternion_to_matrix(q) * scale
        result[:3, 3] = self._move(matrix[:3, 3], dt)
        return result


class PalmSmoother(PoseSmoother):
    """Smooths the pose of a palm. A hand is much faster than a head, so motion comes through sooner.

    One camera sees the place in the picture far better than the distance. They are smoothed apart:
    the noise of the distance does not shake the picture, and a wave does not let that noise through.
    """

    POSITION_BETA = 80.0  # of x / z and y / z
    DISTANCE_BETA = 4.0  # of the logarithm of the distance
    ROTATION_BETA = 5.0

    def _reset(self) -> None:
        super()._reset()
        self._distance = OneEuroFilter(self._position.min_cutoff, self.DISTANCE_BETA)

    def _move(self, position: Array, dt: float) -> Array:
        away = -position[2]
        direction = self._position(position / away, dt)
        return direction * math.exp(float(self._distance(np.log([away]), dt)[0]))


class FaceSmoother:
    """Smooths every movement of the face by itself, so that a blink does not let the noise of
    the rest through. The eyelids and the mouth are fast and get a weaker filter."""

    RESET_AFTER_S = 0.5
    MIN_CUTOFF = 0.5
    BETA, FAST_BETA = 1.5, 2.5
    FAST = ("eyeBlink", "jaw", "mouth")

    def __init__(self, names: Sequence[str]) -> None:
        self._beta = np.array(
            [self.FAST_BETA if name.startswith(self.FAST) else self.BETA for name in names]
        )
        self._time = 0.0
        self.reset()

    def reset(self) -> None:
        """The next values come through as they are."""
        self._filter = OneEuroFilter(self.MIN_CUTOFF, self._beta, separate=True)

    def __call__(self, values: Array, time_s: float) -> Array:
        dt = time_s - self._time
        self._time = time_s
        if not 0 < dt < self.RESET_AFTER_S:
            self.reset()
        return self._filter(values, dt)


class MaskSmoother:
    """Calms the flicker of a mask with values 0 to 1.

    Small changes are mostly noise and come through slowly, large ones are motion and
    come through at once.
    """

    RESET_AFTER_S = 0.5
    # Weight of a new mask where little changes, at 30 masks per second.
    STILL_WEIGHT = 0.2
    # Changes up to the first value are noise, from the second one on they are motion.
    NOISE, MOTION = 0.1, 0.35
    # Neighbours decide together, otherwise single pixels would still blink.
    SPREAD = 1.5

    def __init__(self) -> None:
        self._time = 0.0
        self._value: Mask | None = None

    def __call__(self, mask: Mask, time_s: float) -> Mask:
        dt = time_s - self._time
        self._time = time_s
        if self._value is None or not 0 < dt < self.RESET_AFTER_S:
            self._value = mask.copy()  # the caller may reuse its buffer
            return self._value
        change = mask - self._value
        size = cv2.GaussianBlur(np.abs(change), (0, 0), self.SPREAD)
        motion = np.clip((size - self.NOISE) / (self.MOTION - self.NOISE), 0.0, 1.0)
        still = 1.0 - (1.0 - self.STILL_WEIGHT) ** (dt * 30.0)
        self._value = np.asarray(
            self._value + (still + (1.0 - still) * motion) * change, dtype=np.float32
        )
        return self._value
