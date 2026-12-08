"""Rýchle testy mozgu na umelých „šupinách“ (bez modelov a bez fotiek).

Spusti: cd brain && python -m pytest -q
"""

from __future__ import annotations

import cv2
import numpy as np
import pytest

from supina_brain import label as L
from supina_brain.brain import Brain
from supina_brain.features import Features, extract, prepare
from supina_brain.verify import inliers


def scales(seed: int, w: int = 960, h: int = 400) -> np.ndarray:
    """Umelý bok ryby: náhodné „šupiny“ (elipsy) s textúrou."""
    rng = np.random.default_rng(seed)
    img = np.full((h, w, 3), 120, np.uint8)
    for _ in range(900):
        c = (int(rng.integers(0, w)), int(rng.integers(0, h)))
        ax = (int(rng.integers(6, 26)), int(rng.integers(5, 18)))
        col = tuple(int(v) for v in rng.integers(40, 230, 3))
        cv2.ellipse(img, c, ax, float(rng.uniform(0, 180)), 0, 360, col, -1)
    return cv2.GaussianBlur(img, (3, 3), 0)


def photo_again(img: np.ndarray, angle: float = 4, scale: float = 0.93,
                light: float = 1.15) -> np.ndarray:
    """Tá istá ryba odfotená znova: iný uhol, vzdialenosť a svetlo."""
    h, w = img.shape[:2]
    m = cv2.getRotationMatrix2D((w / 2, h / 2), angle, scale)
    out = cv2.warpAffine(img, m, (w, h), borderMode=cv2.BORDER_REFLECT)
    return cv2.convertScaleAbs(out, alpha=light, beta=-10)


def feats(img: np.ndarray) -> Features:
    return extract(*prepare(img, frame=False))


@pytest.fixture(scope="module")
def fish() -> dict[str, Features]:
    a, b = scales(1), scales(2)
    return {
        "a": feats(a),
        "a2": feats(photo_again(a)),
        "b": feats(b),
        "b2": feats(photo_again(b, angle=-3, scale=1.05, light=0.9)),
        "c": feats(scales(3)),
    }


def test_same_fish_matches_other_does_not(fish):
    same = inliers(fish["a"], fish["a2"])
    other = inliers(fish["a"], fish["b"])
    assert same >= 40, same
    assert other <= 8, other


def test_degenerate_or_implausible_geometry_is_rejected(fish):
    """Omyl z brehu: veľa šupín jednej ryby „sedelo“ na jeden bod druhej
    (mierka ≈ 0). Taká transformácia nie je ryba, skóre musí byť 0."""
    a = fish["a"]
    one = Features(np.repeat(a.xy[:1], len(a), axis=0), a.des.copy())
    assert inliers(a, one) == 0
    # Tá istá ryba zmenšená na tretinu: mimo povolenej mierky.
    small = Features(a.xy / 3, a.des.copy())
    assert inliers(a, small) == 0
    # Mierne priblíženie a natočenie ostáva zhodou.
    th = np.radians(5)
    rot = np.array([[np.cos(th), -np.sin(th)], [np.sin(th), np.cos(th)]], np.float32) * 1.1
    assert inliers(a, Features(a.xy @ rot.T + 20, a.des.copy())) >= 40


def test_brain_identifies_and_says_new(fish):
    brain = Brain(threshold=15)
    brain.add("matilda", fish["a"], "a")
    brain.add("jazvec", fish["b"], "b")
    d = brain.identify(fish["a2"])
    assert not d.is_new
    assert d.best.fish_id == "matilda"
    assert d.best.confidence > 0.9
    d = brain.identify(fish["b2"])
    assert d.best.fish_id == "jazvec"
    assert brain.identify(fish["c"]).is_new


def test_brain_allowed_limits_gallery(fish):
    brain = Brain(threshold=15)
    brain.add("matilda", fish["a"])
    brain.add("jazvec", fish["b"])
    d = brain.identify(fish["a2"], allowed={"jazvec"})
    assert d.is_new
    assert all(c.fish_id == "jazvec" for c in d.candidates)


def test_calibrate_threshold_above_impostors():
    brain = Brain()
    brain.calibrate(genuine=[60, 80, 120, 140], impostor=[1, 2, 3, 3, 4, 9])
    assert 9 < brain.threshold <= 11
    assert brain.confidence(brain.threshold) == pytest.approx(0.5)
    assert brain.confidence(100) > 0.9
    assert brain.confidence(3) < 0.5


def test_label_groups_and_calibration():
    items = [L.Item(n, [Features(np.zeros((0, 2)), np.zeros((0, 128)))], None)
             for n in ["a1", "a2", "a3", "b1", "c1"]]
    for it in items:  # calibration preskakuje položky bez príznakov
        it.feats = [None]
    s = {(i, j): 2 for i in range(5) for j in range(i + 1, 5)}
    s[(0, 1)], s[(1, 2)], s[(0, 2)] = 90, 40, 12
    groups = L._groups(5, s, 15)
    assert sorted(map(sorted, groups)) == [[0, 1, 2], [3], [4]]
    labels = {"a1": "A", "a2": "A", "a3": "A", "b1": "B", "c1": "C"}
    cal = L.calibration(items, s, labels)
    assert cal["fish"] == 3 and cal["photos"] == 5
    assert cal["threshold"] >= L.MIN_THRESHOLD  # malá vzorka: poistka
    assert cal["missed_matches"] == 0


def fish_mask(head_right: bool = True) -> np.ndarray:
    """Silueta kapra: telo, koreň chvosta a chvostová plutva vľavo."""
    m = np.zeros((300, 900), np.uint8)
    cv2.ellipse(m, (520, 150), (330, 120), 0, 0, 360, 255, -1)  # telo
    cv2.ellipse(m, (720, 160), (150, 105), 0, 0, 360, 255, -1)  # hlava
    cv2.rectangle(m, (120, 125), (230, 175), 255, -1)  # koreň chvosta
    cv2.fillPoly(m, [np.array([[130, 150], [20, 30], [70, 150], [20, 270]])],
                 255)  # plutva
    return m if head_right else cv2.flip(m, 1)


def test_head_direction_from_shape():
    from supina_brain.segment import shape_head_score
    assert shape_head_score(fish_mask(True)) > 0.3
    assert shape_head_score(fish_mask(False)) < -0.3
    blob = np.zeros((200, 600), np.uint8)
    cv2.ellipse(blob, (300, 100), (280, 90), 0, 0, 360, 255, -1)
    assert abs(shape_head_score(blob)) < 0.1  # vajce: nevie
