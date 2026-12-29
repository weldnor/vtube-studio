"""Camera capture, person mask and head pose, served to Godot over local TCP."""

import os

# Hardware transforms make Media Foundation take many seconds to open a camera.
# OpenCV reads the variable while it is being imported, so it is set before any submodule.
os.environ.setdefault("OPENCV_VIDEOIO_MSMF_ENABLE_HW_TRANSFORMS", "0")
