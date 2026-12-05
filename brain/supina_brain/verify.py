"""Geometrické overenie: zhodné body musia sedieť v rovnakom usporiadaní.

To je jadro „identity“ ryby. Dva rôzne kapre majú podobné šupiny, ale
nikdy nie rovnakú mapu ich polôh, nepravidelností a jaziev. Počet bodov,
ktoré prežijú overenie (inliers), je skóre zhody.
"""

from __future__ import annotations

import cv2
import numpy as np

from .features import Features

_flann = cv2.FlannBasedMatcher(dict(algorithm=1, trees=4), dict(checks=48))


def inliers(a: Features, b: Features, ratio: float = 0.8) -> int:
    if len(a) < 8 or len(b) < 8:
        return 0
    pairs = _flann.knnMatch(a.des, b.des, k=2)
    good = [m for m, n in (p for p in pairs if len(p) == 2)
            if m.distance < ratio * n.distance]
    if len(good) < 8:
        return 0
    src = a.xy[[m.queryIdx for m in good]]
    dst = b.xy[[m.trainIdx for m in good]]
    # Podobnostná/afinná transformácia: ryba môže byť inak natočená,
    # priblížená a trochu skosená, ale nie ľubovoľne deformovaná.
    _, mask = cv2.estimateAffinePartial2D(
        src, dst, method=cv2.RANSAC, ransacReprojThreshold=6.0,
        maxIters=4000, confidence=0.999, refineIters=10,
    )
    return int(mask.sum()) if mask is not None else 0
