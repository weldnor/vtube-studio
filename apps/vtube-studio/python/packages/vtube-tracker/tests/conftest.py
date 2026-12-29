import os
from pathlib import Path

import pytest
from vtube_tracker import models

# Intel IoT DevKit sample videos, CC BY 4.0: a woman turns her head in front of a camera.
VIDEO = (
    "https://github.com/intel-iot-devkit/sample-videos/raw/master/head-pose-face-detection-female.mp4",
    "e9290821ac0e0a186e8f5cae5e3b56e8062921642d46a5f65f1ca5b311811fc5",
)


@pytest.fixture(scope="session")
def head_video() -> Path:
    try:
        return models.fetch_path(VIDEO)
    except models.ModelError as error:
        # CI must not turn green without the tests on a recorded video.
        if os.environ.get("CI"):
            raise
        pytest.skip(str(error))
