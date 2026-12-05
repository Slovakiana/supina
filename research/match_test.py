"""Prvý test rozpoznávania kaprov podľa šupín (SIFT + RANSAC).

Dáta: Zenodo 7214419 (CC BY 4.0), rozbalené Carp_Processed_0*.zip.
Galéria = prvá fotka každej ryby v termíne A, otázky = všetky fotky
v termíne B. Pre každú otázku zoradíme ryby podľa počtu geometricky
overených zhodných bodov a meriame, či je správna ryba na 1. alebo
v top 3 miestach.

Použitie: python3 -I match_test.py <koreň_dát> <termín_A> <termín_B> [ROI1] [fotiek_na_rybu]
"""

import os
import sys

import cv2
import numpy as np

root, ses_a, ses_b = sys.argv[1:4]
roi = sys.argv[4] if len(sys.argv) > 4 else "ROI1"
per_fish = int(sys.argv[5]) if len(sys.argv) > 5 else 2

sift = cv2.SIFT_create(nfeatures=800)
clahe = cv2.createCLAHE(clipLimit=2.0, tileGridSize=(8, 8))
matcher = cv2.FlannBasedMatcher(dict(algorithm=1, trees=4), dict(checks=32))


def fish_id(dirname: str) -> str:
    return "".join(ch for ch in dirname if ch.isdigit())


def features(path: str):
    img = cv2.imread(path, cv2.IMREAD_GRAYSCALE)
    img = clahe.apply(img)
    return sift.detectAndCompute(img, None)


def load(session: str, first_only: bool, skip_first: bool = False):
    out = []
    base = os.path.join(root, session, roi)
    for d in sorted(os.listdir(base)):
        files = sorted(os.listdir(os.path.join(base, d)))
        pick = files[:1] if first_only else files[int(skip_first):][:per_fish]
        for f in pick:
            kp, des = features(os.path.join(base, d, f))
            if des is not None:
                out.append((fish_id(d), kp, des))
    return out


def score(q, g) -> int:
    _, kq, dq = q
    _, kg, dg = g
    pairs = matcher.knnMatch(dq, dg, k=2)
    good = [m for m, n in (p for p in pairs if len(p) == 2)
            if m.distance < 0.75 * n.distance]
    if len(good) < 8:
        return len(good) // 2
    src = np.float32([kq[m.queryIdx].pt for m in good])
    dst = np.float32([kg[m.trainIdx].pt for m in good])
    _, mask = cv2.findHomography(src, dst, cv2.RANSAC, 5.0)
    return int(mask.sum()) if mask is not None else 0


gallery = load(ses_a, first_only=True)
# Pri rovnakom termíne sa galériová fotka nepoužije ako otázka.
queries = load(ses_b, first_only=False, skip_first=ses_a == ses_b)
known = {g[0] for g in gallery}
queries = [q for q in queries if q[0] in known]

top1 = top3 = 0
for q in queries:
    ranked = sorted(gallery, key=lambda g: -score(q, g))
    ids = [g[0] for g in ranked]
    top1 += ids[0] == q[0]
    top3 += q[0] in ids[:3]

n = len(queries)
print(f"{roi} {ses_a}->{ses_b}: ryb {len(gallery)}, otázok {n}, "
      f"top1 {top1 / n:.1%}, top3 {top3 / n:.1%}")
