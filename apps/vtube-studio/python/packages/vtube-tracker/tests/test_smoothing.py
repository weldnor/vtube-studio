import math
from itertools import pairwise

import numpy as np
import pytest
from vtube_protocol import FACE_MOVEMENTS
from vtube_tracker.analysis import yaw_degrees
from vtube_tracker.smoothing import (
    FaceSmoother,
    MaskSmoother,
    PoseSmoother,
    matrix_to_quaternion,
    quaternion_to_matrix,
)


def yaw(degrees: float, position: tuple[float, float, float] = (0, 0, -50)) -> np.ndarray:
    a = math.radians(degrees)
    m = np.eye(4)
    m[:3, :3] = [[math.cos(a), 0, math.sin(a)], [0, 1, 0], [-math.sin(a), 0, math.cos(a)]]
    m[:3, 3] = position
    return m


@pytest.mark.parametrize("degrees", [0, 30, 90, 179, -120])
def test_quaternion_roundtrip(degrees: float) -> None:
    m = yaw(degrees)[:3, :3]
    assert np.allclose(quaternion_to_matrix(matrix_to_quaternion(m)), m)


def test_still_head_does_not_shake() -> None:
    rng = np.random.default_rng(1)
    smoother = PoseSmoother(0.5)
    noise = [rng.normal(0, 0.05, 3) for _ in range(150)]
    out = [smoother(yaw(0, tuple(n + [0, 0, -50])), i / 30) for i, n in enumerate(noise)]
    x = np.array([m[0, 3] for m in out[30:]])
    # 720p, 63 degrees of vertical FOV, 50 cm away: the spec allows 2 px of shaking.
    pixels = x / 50 * 360 / math.tan(math.radians(31.5))
    assert np.ptp(pixels) <= 2.0
    assert np.std(x) < np.std([n[0] for n in noise]) / 2


def test_turn_is_followed() -> None:
    smoother = PoseSmoother(0.5)
    angles = [yaw_degrees(smoother(yaw(min(i, 30)), i / 30)) for i in range(60)]
    assert all(b >= a - 1e-6 for a, b in pairwise(angles))
    assert angles[-1] == pytest.approx(30, abs=1)
    assert abs(angles[29] - 29) < 5


def test_zero_strength_is_off() -> None:
    m = yaw(12)
    assert PoseSmoother(0)(m, 1.0) is m


def test_noise_of_a_still_mask_is_halved() -> None:
    rng = np.random.default_rng(1)
    smoother = MaskSmoother()
    raw = [np.clip(rng.normal(0.5, 0.06, (36, 64)), 0, 1).astype(np.float32) for _ in range(60)]
    smooth = [smoother(mask, i / 30) for i, mask in enumerate(raw)]
    before, after = (np.abs(np.diff(masks[10:], axis=0)).mean() for masks in (raw, smooth))
    assert after < before / 2


def test_mask_follows_motion_at_once() -> None:
    smoother = MaskSmoother()
    left, right = np.zeros((2, 36, 64), np.float32)
    left[10:26, 5:25] = 1.0
    right[10:26, 35:55] = 1.0
    for i in range(10):
        smoother(left, i / 30)
    moved = smoother(right, 10 / 30)
    assert moved[12:24, 37:53].min() > 0.95  # the new place
    assert moved[12:24, 7:23].max() < 0.05  # the old one


def test_mask_starts_again_after_a_pause() -> None:
    smoother = MaskSmoother()
    smoother(np.zeros((36, 64), np.float32), 0.0)
    after = np.full((36, 64), 0.1, np.float32)
    assert np.allclose(smoother(after, 1.0), after)


BLINK = [FACE_MOVEMENTS.index(name) for name in ("eyeBlinkLeft", "eyeBlinkRight")]


def test_a_blink_is_not_smoothed_away() -> None:
    smoother = FaceSmoother(FACE_MOVEMENTS)
    values = np.zeros((40, len(FACE_MOVEMENTS)))
    values[20:25, BLINK] = np.array([0.5, 1.0, 1.0, 1.0, 0.5])[:, None]  # 150 ms
    out = np.array([smoother(v, 1.0 + i / 30) for i, v in enumerate(values)])
    assert out[:, BLINK].max(axis=0).min() >= 0.8
    assert np.delete(out, BLINK, axis=1).max() == 0


def test_noise_of_a_still_face_is_halved_even_during_blinks() -> None:
    rng = np.random.default_rng(1)
    smoother = FaceSmoother(FACE_MOVEMENTS)
    raw = np.clip(0.3 + rng.normal(0, 0.02, (300, len(FACE_MOVEMENTS))), 0, 1)
    still = [i for i in range(len(FACE_MOVEMENTS)) if i not in BLINK]
    calm = np.array([smoother(v, 1.0 + i / 30) for i, v in enumerate(raw)])[30:]
    assert (calm.std(axis=0) <= raw[30:].std(axis=0) / 2).all()
    raw[::10, BLINK] = 1.0
    smoother = FaceSmoother(FACE_MOVEMENTS)
    blinking = np.array([smoother(v, 1.0 + i / 30) for i, v in enumerate(raw)])[30:]
    assert np.allclose(blinking[:, still], calm[:, still])
