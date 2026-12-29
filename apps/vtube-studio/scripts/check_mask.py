"""Compare person masks on chosen video frames, to judge background replacement.

Run from `python/`, then render the results with godot/tests/check_mask.gd:
    uv run python ../scripts/check_mask.py <video> <folder> <frame number> ...

Variants of the mask:
    small       what the tracker sends: 256x144
    late        the same mask, one frame late, as when the model misses a frame
    full        the mask at the size of the frame
    multiclass  another model (selfie_multiclass_256x256), at the size of the frame
"""

from __future__ import annotations

import sys
import time
from pathlib import Path

import cv2
import mediapipe as mp
import numpy as np
from mediapipe.tasks import python as tasks
from mediapipe.tasks.python import vision
from vtube_tracker import models
from vtube_tracker.analysis import MASK_SIZE

MULTICLASS = (
    f"{models.BASE_URL}/image_segmenter/selfie_multiclass_256x256/float32/1/selfie_multiclass_256x256.tflite",
    "c6748b1253a99067ef71f7e26ca71096cd449baefa8f101900ea23016507e0e0",
)
SIZE = (1280, 720)


class Segmenter:
    def __init__(self, model: tuple[str, str], *, background_first: bool) -> None:
        self._background_first = background_first
        self.times: list[float] = []
        self._segmenter = vision.ImageSegmenter.create_from_options(
            vision.ImageSegmenterOptions(
                base_options=tasks.BaseOptions(model_asset_buffer=models.fetch(model)),
                running_mode=vision.RunningMode.IMAGE,
                output_confidence_masks=True,
                output_category_mask=False,
            )
        )

    def __call__(self, frame: np.ndarray) -> np.ndarray:
        image = mp.Image(image_format=mp.ImageFormat.SRGB, data=np.ascontiguousarray(frame))
        started = time.perf_counter()
        masks = self._segmenter.segment(image).confidence_masks
        self.times.append(time.perf_counter() - started)
        if self._background_first:
            confidence = 1.0 - np.squeeze(masks[0].numpy_view())
        else:
            confidence = np.squeeze(masks[-1].numpy_view())
        return (np.clip(confidence, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)


def main() -> None:
    video, folder = Path(sys.argv[1]), Path(sys.argv[2])
    wanted = {int(number) for number in sys.argv[3:]}
    folder.mkdir(parents=True, exist_ok=True)
    selfie = Segmenter(models.SEGMENTER, background_first=False)
    full = Segmenter(models.SEGMENTER, background_first=False)
    multiclass = Segmenter(MULTICLASS, background_first=True)
    capture = cv2.VideoCapture(str(video))
    previous = None
    for number in range(max(wanted) + 1):
        ok, bgr = capture.read()
        if not ok:
            raise SystemExit(f"The video has only {number} frames.")
        if number in wanted:
            frame = cv2.cvtColor(cv2.resize(bgr, SIZE), cv2.COLOR_BGR2RGB)
            masks = {
                "small": selfie(cv2.resize(frame, MASK_SIZE, interpolation=cv2.INTER_AREA)),
                "full": full(frame),
                "multiclass": multiclass(frame),
            }
            if previous is not None:
                before = cv2.cvtColor(cv2.resize(previous, SIZE), cv2.COLOR_BGR2RGB)
                masks["late"] = selfie(cv2.resize(before, MASK_SIZE, interpolation=cv2.INTER_AREA))
            name = f"{video.stem}-{number}"
            cv2.imwrite(str(folder / f"{name}.frame.png"), cv2.cvtColor(frame, cv2.COLOR_RGB2BGR))
            for variant, mask in masks.items():
                cv2.imwrite(str(folder / f"{name}.{variant}.mask.png"), mask)
        previous = bgr
    for label, segmenter in (("small", selfie), ("full", full), ("multiclass", multiclass)):
        print(f"{label}: {1000 * float(np.median(segmenter.times)):.1f} ms per frame")


if __name__ == "__main__":
    main()
