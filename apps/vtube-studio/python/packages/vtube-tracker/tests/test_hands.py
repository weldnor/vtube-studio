import math

import numpy as np
import pytest
from vtube_tracker.hands import Detection, SideKeeper
from vtube_tracker.smoothing import PalmSmoother, PoseSmoother

# Pixels of a 720p frame for x / z = 1, with 63 degrees of vertical FOV.
FOCAL = 360 / math.tan(math.radians(31.5))


def hand(side: str, x: float, *, y: float = 0.5, score: float = 0.95) -> Detection:
    """An open hand whose palm is 0.1 of the frame long."""
    image = np.zeros((21, 2)) + [x, y]
    image[0] += [0.0, 0.08]
    for i, knuckle in enumerate((5, 9, 13, 17)):
        image[knuckle] += [0.03 - 0.02 * i, -0.02]
    return Detection(side, score, image, np.zeros((21, 3)), "", 0.0)


def play(keeper: SideKeeper, *frames: list[Detection], start: int = 0) -> list[list[str]]:
    """The sides of every frame, at 30 frames per second."""
    return [sorted(keeper(hands, 1.0 + (start + i) / 30)) for i, hands in enumerate(frames)]


def test_a_hand_of_one_frame_is_left_out() -> None:
    right = hand("right", 0.5)
    shown = play(SideKeeper(), *[[right]] * 10, [right, hand("left", 1.2)], *[[right]] * 5)
    assert shown[3:] == [["right"]] * 13


def test_a_new_hand_appears_within_a_tenth_of_a_second() -> None:
    shown = play(SideKeeper(), *[[hand("left", 0.5)]] * 4)
    assert shown[0] == []
    assert shown[3] == ["left"]


def test_a_hand_found_twice_is_one_hand() -> None:
    right = hand("right", 0.5)
    shown = play(SideKeeper(), *[[right]] * 5, *[[right, hand("left", 0.55, score=0.9)]] * 10)
    assert shown[5:] == [["right"]] * 10


def test_two_hands_may_touch() -> None:
    keeper = SideKeeper()
    play(keeper, *[[hand("right", 0.4), hand("left", 0.8)]] * 5)
    path = [[hand("right", 0.4 + 0.03 * i), hand("left", 0.8 - 0.01 * i)] for i in range(9)]
    assert play(keeper, *path, start=5) == [["left", "right"]] * 9


def test_a_short_mistake_does_not_change_the_side() -> None:
    right, wrong = hand("right", 0.5), hand("left", 0.5)
    shown = play(SideKeeper(), *[[right]] * 5, *[[wrong]] * 10, *[[right]] * 5)
    assert shown[3:] == [["right"]] * 17


def test_a_wrong_first_side_is_corrected() -> None:
    shown = play(SideKeeper(), *[[hand("left", 0.5)]] * 5, *[[hand("right", 0.5)]] * 30)
    assert shown[4] == ["left"]
    assert shown[-1] == ["right"]


def test_the_side_of_a_fast_hand_is_not_believed() -> None:
    keeper = SideKeeper()
    play(keeper, *[[hand("right", 0.5)]] * 5)
    waves = [[hand("left", 0.5 + 0.2 * math.sin(i * 1.5))] for i in range(60)]
    assert play(keeper, *waves, start=5) == [["right"]] * 60


def test_a_fast_hand_keeps_its_side_after_a_short_gap() -> None:
    right, further = hand("right", 0.4), hand("left", 1.0)
    shown = play(SideKeeper(), *[[right]] * 5, *[[]] * 3, *[[further]] * 5)
    assert shown[8:] == [["right"]] * 5


def test_a_hand_does_not_take_the_place_of_the_lost_one() -> None:
    right, left = hand("right", 0.4), hand("left", 0.78)
    shown = play(SideKeeper(), *[[right, left]] * 5, *[[left]] * 20)
    assert shown[5:] == [["left"]] * 20


def test_one_wrong_hand_of_two_keeps_its_side() -> None:
    # Both cannot be the right one.
    pair = [hand("right", 0.4), hand("left", 1.2)]
    keeper = SideKeeper()
    play(keeper, *[pair] * 5)
    for i in range(30):
        found = keeper([hand("right", 0.4), hand("right", 1.2)], 1.0 + (5 + i) / 30)
        assert found["right"].centre[0] < found["left"].centre[0]


def test_both_swapped_hands_are_corrected() -> None:
    keeper = SideKeeper()
    play(keeper, *[[hand("right", 0.4), hand("left", 1.2)]] * 5)
    for i in range(30):
        found = keeper([hand("left", 0.4), hand("right", 1.2)], 1.0 + (5 + i) / 30)
    assert found["left"].centre[0] < found["right"].centre[0]


def place(x: float, z: float = -60.0) -> np.ndarray:
    m = np.eye(4)
    m[:3, 3] = [x, 0, z]
    return m


def lag(smoother: PoseSmoother) -> float:
    """The mean error in pixels of a palm that waves 15 cm to both sides once a second."""
    path = [15 * math.sin(2 * math.pi * i / 30) for i in range(90)]
    out = [smoother(place(x), 1.0 + i / 30)[0, 3] for i, x in enumerate(path)]
    return float(np.abs(np.subtract(out, path))[30:].mean() / 60 * FOCAL)


def test_a_waving_hand_is_followed_closely() -> None:
    assert lag(PalmSmoother(0.5)) < 6
    assert lag(PalmSmoother(0.5)) < lag(PoseSmoother(0.5)) / 2


def test_a_still_hand_does_not_shake() -> None:
    rng = np.random.default_rng(1)
    smoother = PalmSmoother(0.5)
    # The distance is much less certain than the place in the picture.
    noise = rng.normal(0, [0.1, 1.0], (150, 2))
    out = [smoother(place(x, -60 + z), 1.0 + i / 30) for i, (x, z) in enumerate(noise)]
    x = np.array([m[0, 3] / -m[2, 3] for m in out[30:]]) * FOCAL
    assert np.ptp(x) <= 4
    assert np.std([m[2, 3] for m in out[30:]]) < 0.5


def test_smoothing_keeps_the_place_of_a_hand_at_rest() -> None:
    smoother = PalmSmoother(0.5)
    for i in range(10):
        result = smoother(place(12, -45), 1.0 + i / 30)
    assert result[:3, 3] == pytest.approx([12, 0, -45])
