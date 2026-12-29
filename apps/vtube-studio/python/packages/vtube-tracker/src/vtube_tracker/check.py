"""Runs every model once, to see that nothing is missing in an installation or a build."""

from __future__ import annotations

import numpy as np

from .analysis import Analyzer, MaskAnalyzer, PoseAnalyzer
from .hands import HandAnalyzer


def run_models() -> None:
    frame = np.zeros((360, 640, 3), np.uint8)
    analyzers: tuple[Analyzer, ...] = (MaskAnalyzer(lambda: True), PoseAnalyzer(), HandAnalyzer())
    for analyzer in analyzers:
        analyzer.process(frame, 0, 0)
        analyzer.close()
