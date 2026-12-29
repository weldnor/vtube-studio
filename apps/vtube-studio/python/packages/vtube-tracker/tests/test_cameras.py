import cv2
import pytest
from vtube_tracker import cameras
from vtube_tracker.cameras import CameraError, CameraInfo, CameraRequest, find_camera

KNOWN = [CameraInfo(0, "Brio 100"), CameraInfo(2, "Brio 100 IR")]


@pytest.mark.parametrize(
    ("device", "index"), [(0, 0), ("2", 2), ("brio 100", 0), ("Brio 100 IR", 2), ("ir", 2)]
)
def test_find_camera(device: int | str, index: int) -> None:
    assert find_camera(device, KNOWN).index == index


@pytest.mark.parametrize("device", [1, "", "Webcam"])
def test_missing_camera_names_the_available_ones(device: int | str) -> None:
    with pytest.raises(CameraError, match="0: Brio 100, 2: Brio 100 IR"):
        find_camera(device, KNOWN)


def test_own_virtual_camera_is_hidden(monkeypatch: pytest.MonkeyPatch) -> None:
    devices = [CameraInfo(0, "OBS Virtual Camera"), CameraInfo(1, "vtube-studio"), KNOWN[1]]
    monkeypatch.setattr(cameras, "enumerate_cameras", lambda backend: devices)
    assert cameras.list_cameras() == [KNOWN[1]]


def test_busy_camera(monkeypatch: pytest.MonkeyPatch) -> None:
    class Busy:
        def isOpened(self) -> bool:
            return True

        def set(self, *_: object) -> bool:
            return True

        def read(self) -> tuple[bool, None]:
            return False, None

        def release(self) -> None:
            pass

    monkeypatch.setattr(cameras, "enumerate_cameras", lambda backend: KNOWN[:1])
    monkeypatch.setattr(cv2, "VideoCapture", lambda *_: Busy())
    with pytest.raises(CameraError, match="'Brio 100'.*used by another application"):
        cameras.open_camera(CameraRequest())
