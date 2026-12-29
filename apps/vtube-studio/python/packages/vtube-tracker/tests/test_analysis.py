from pathlib import Path

import cv2
import numpy as np
from vtube_protocol import FACE_MOVEMENTS, PacketType, unpack_expression, unpack_pose
from vtube_tracker.analysis import MaskAnalyzer, PoseAnalyzer, mp_image, yaw_degrees

# The head turns to one side and then to the other; the head is still.
TURN = (480, 110)
STILL = (600, 50)


def frames(path: Path, start: int, count: int) -> list[np.ndarray]:
    capture = cv2.VideoCapture(str(path))
    capture.set(cv2.CAP_PROP_POS_FRAMES, start)
    result = [capture.read()[1] for _ in range(count)]
    capture.release()
    return [cv2.cvtColor(frame, cv2.COLOR_BGR2RGB) for frame in result]


def test_mask_covers_the_person(head_video: Path) -> None:
    analyzer = MaskAnalyzer()
    for i, frame in enumerate(frames(head_video, 0, 5)):
        mask = analyzer.mask(frame, i * 83_000)
    assert mask.shape == (144, 256)
    assert mask[90:110, 118:138].mean() > 240  # face and neck
    assert mask[:40, :40].mean() < 15  # a corner of the room
    empty = np.full((720, 1280, 3), 90, np.uint8)
    for i in range(10, 20):
        mask = analyzer.mask(empty, i * 83_000)
    assert mask.mean() < 25
    analyzer.close()


def test_accurate_mask_covers_the_person_too(head_video: Path) -> None:
    accurate = [True]
    analyzer = MaskAnalyzer(lambda: accurate[0])
    pictures = frames(head_video, 0, 10)
    for i, frame in enumerate(pictures[:5]):
        mask = analyzer.mask(frame, i * 83_000)
    assert mask.shape == (144, 256)
    assert mask[90:110, 118:138].mean() > 240
    assert mask[:40, :40].mean() < 5
    # The quality changes without a restart, and the second model goes away.
    accurate[0] = False
    for i, frame in enumerate(pictures[5:], 5):
        mask = analyzer.mask(frame, i * 83_000)
    assert mask[90:110, 118:138].mean() > 240
    assert analyzer._second is None
    analyzer.close()


def test_accurate_mask_is_empty_without_a_person() -> None:
    analyzer = MaskAnalyzer(lambda: True)
    mask = analyzer.mask(np.full((720, 1280, 3), 90, np.uint8), 0)
    assert mask.mean() < 25
    analyzer.close()


def yaws(path: Path, part: tuple[int, int], smoothing: float) -> list[float]:
    analyzer = PoseAnalyzer(lambda: smoothing)
    result = []
    for i, frame in enumerate(frames(path, *part)):
        matrix, found = analyzer.pose(frame, i * 83_000)
        if found:
            result.append(yaw_degrees(matrix))
            assert matrix[2, 3] < -10  # in front of the camera, centimetres
    analyzer.close()
    return result


def test_pose_follows_the_head(head_video: Path) -> None:
    turn = yaws(head_video, TURN, 0.5)
    assert len(turn) > TURN[1] * 0.9
    assert min(turn) < -30
    assert max(turn) > 25
    # The video has 12 FPS and the head really turns up to 21 degrees between frames.
    assert np.abs(np.diff(turn)).max() < 25


def test_smoothing_reduces_the_jitter_of_a_still_head(head_video: Path) -> None:
    raw, smooth = (np.std(np.diff(yaws(head_video, STILL, s))) for s in (0.0, 0.5))
    assert smooth < raw * 0.7


def test_no_face_is_reported() -> None:
    analyzer = PoseAnalyzer()
    assert not analyzer.pose(np.zeros((432, 768, 3), np.uint8), 0)[1]
    analyzer.close()


def test_expression_of_the_eyes_is_named_for_the_user(head_video: Path) -> None:
    """The camera sees the left eye of the user on the right side of the picture."""
    frame = cv2.resize(frames(head_video, 749, 1)[0], (640, 360))
    finder = PoseAnalyzer()
    face = finder._landmarker.detect_for_video(mp_image(frame), 0).face_landmarks[0]
    finder.close()
    height, width = frame.shape[:2]

    def closed(ids: tuple[int, ...]) -> tuple[float, float]:
        """How far the left and the right eye are closed when this one is painted over."""
        x = [face[i].x * width for i in ids]
        y = [face[i].y * height for i in ids]
        radius = int((max(x) - min(x)) * 0.75)
        centre = (int(np.mean(x)), int(np.mean(y)))
        painted = frame.copy()
        skin = painted[centre[1] + radius + 4, centre[0]].tolist()
        cv2.ellipse(painted, centre, (radius, max(3, radius // 2)), 0, 0, 360, skin, -1)
        lid = (centre[0] - radius, centre[1] + 2), (centre[0] + radius, centre[1] + 2)
        cv2.line(painted, *lid, (60, 40, 30), 1)
        analyzer = PoseAnalyzer(with_expression=True)
        for i in range(10):
            packets = analyzer.process(painted, i, i * 33_000)
        analyzer.close()
        assert unpack_pose(packets[PacketType.POSE][32:])[1], "the face is still found"
        payload = packets[PacketType.EXPRESSION][32:]
        values, found = unpack_expression(payload)
        assert found
        assert np.allclose(values, analyzer.expression)
        scores = dict(zip(FACE_MOVEMENTS, values, strict=True))
        return scores["eyeBlinkLeft"], scores["eyeBlinkRight"]

    left, right = closed((263, 362, 386, 374))
    assert left - right > 0.17
    left, right = closed((33, 133, 159, 145))
    assert right - left > 0.17


def test_expression_comes_from_one_run_of_the_model(head_video: Path) -> None:
    analyzer = PoseAnalyzer(with_expression=True)
    detect = analyzer._landmarker.detect_for_video
    runs = []
    analyzer._landmarker.detect_for_video = lambda *args: runs.append(1) or detect(*args)
    for i, frame in enumerate(frames(head_video, STILL[0], 5)):
        packets = analyzer.process(frame, i, i * 83_000)
    analyzer.close()
    assert len(runs) == 5
    values, found = unpack_expression(packets[PacketType.EXPRESSION][32:])
    assert found
    assert max(values) > 0.05
    assert all(0.0 <= value <= 1.0 for value in values)


def test_no_expression_without_a_face_or_a_request() -> None:
    empty = np.zeros((432, 768, 3), np.uint8)
    analyzer = PoseAnalyzer(with_expression=True)
    packets = analyzer.process(empty, 1, 0)
    assert unpack_expression(packets[PacketType.EXPRESSION][32:]) == ((0.0,) * 51, False)
    analyzer.close()
    analyzer = PoseAnalyzer()
    assert set(analyzer.process(empty, 1, 0)) == {PacketType.POSE}
    analyzer.close()
