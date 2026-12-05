"""Príprava obrázka a lokálne príznaky (odtlačok šupín)."""

from __future__ import annotations

from dataclasses import dataclass

import cv2
import numpy as np

# Pracovná šírka výrezu boku. Väčšia = viac detailov, pomalšie.
WORK_WIDTH = 800
MAX_FEATURES = 1200

_clahe = cv2.createCLAHE(clipLimit=2.0, tileGridSize=(8, 8))
_sift = cv2.SIFT_create(nfeatures=MAX_FEATURES, contrastThreshold=0.02)


@dataclass
class Features:
    """Body (x, y v pixeloch pracovného výrezu) a ich RootSIFT popisy."""

    xy: np.ndarray  # (n, 2) float32
    des: np.ndarray  # (n, 128) float32

    def __len__(self) -> int:
        return len(self.xy)


def flank(img: np.ndarray, *, frame: bool) -> np.ndarray:
    """Vráti šedý výrez šupinovej zóny pripravený na príznaky.

    frame=True: vstup je rám ryby z appky (pomer 2,4 : 1, hlava vpravo,
    tak ako ho uloží foťák alebo editor výrezu). Odreže sa chvost,
    hlava a okraje pri chrbte a bruchu, kde je ryba zaoblená.
    frame=False: vstup už je výrez šupín (napr. dataset Zenodo).
    """
    if img.ndim == 3:
        img = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
    if frame:
        h, w = img.shape
        img = img[int(h * 0.18) : int(h * 0.82), int(w * 0.22) : int(w * 0.76)]
    h, w = img.shape
    scale = WORK_WIDTH / w
    img = cv2.resize(img, (WORK_WIDTH, max(1, round(h * scale))),
                     interpolation=cv2.INTER_AREA)
    return _clahe.apply(img)


def extract(gray: np.ndarray) -> Features:
    """RootSIFT: SIFT normalizovaný L1 a odmocnený (lepšie párovanie)."""
    kps, des = _sift.detectAndCompute(gray, None)
    if des is None or len(kps) == 0:
        return Features(np.zeros((0, 2), np.float32),
                        np.zeros((0, 128), np.float32))
    des = des / (des.sum(axis=1, keepdims=True) + 1e-7)
    des = np.sqrt(des).astype(np.float32)
    xy = np.array([k.pt for k in kps], np.float32)
    return Features(xy, des)


def from_path(path: str, *, frame: bool, mirror: bool = False) -> Features:
    img = cv2.imread(path, cv2.IMREAD_COLOR)
    if img is None:
        raise ValueError(f"Neviem načítať obrázok: {path}")
    if mirror:
        img = cv2.flip(img, 1)
    return extract(flank(img, frame=frame))
