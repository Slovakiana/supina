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


# Obe strany sú normalizované na rovnakú šírku a hlavou vpravo, takže skutočná
# zhoda je blízko identity. Mimo týchto hraníc je to artefakt, nie ryba
# (napr. mnoho šupín jednej ryby „zhodných“ s jedným bodom druhej → mierka ≈ 0).
SCALE_MIN, SCALE_MAX = 0.6, 1.6
ROTATION_MAX = 25.0


def inliers(a: Features, b: Features, ratio: float = 0.8) -> int:
    if len(a) < 8 or len(b) < 8:
        return 0
    pairs = _flann.knnMatch(a.des, b.des, k=2)
    good = [m for m, n in (p for p in pairs if len(p) == 2)
            if m.distance < ratio * n.distance]
    # Jeden bod druhej ryby môže byť partnerom len raz (vyhrá najbližší).
    best: dict[int, cv2.DMatch] = {}
    for m in good:
        if m.trainIdx not in best or m.distance < best[m.trainIdx].distance:
            best[m.trainIdx] = m
    good = list(best.values())
    if len(good) < 8:
        return 0
    src = a.xy[[m.queryIdx for m in good]]
    dst = b.xy[[m.trainIdx for m in good]]
    # Podobnostná transformácia: ryba môže byť trochu inak natočená a
    # priblížená, ale nie ľubovoľne deformovaná.
    M, mask = cv2.estimateAffinePartial2D(
        src, dst, method=cv2.RANSAC, ransacReprojThreshold=6.0,
        maxIters=4000, confidence=0.999, refineIters=10,
    )
    if M is None or mask is None:
        return 0
    scale = float(np.hypot(M[0, 0], M[1, 0]))
    rotation = abs(float(np.degrees(np.arctan2(M[1, 0], M[0, 0]))))
    if not SCALE_MIN <= scale <= SCALE_MAX or rotation > ROTATION_MAX:
        return 0
    return int(mask.sum())
