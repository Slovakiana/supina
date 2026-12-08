"""Nájdenie a vyrezanie ryby z celej fotky z brehu.

1. Detekcia: OWLv2 nájde rybu podľa textu „a fish“ (Apache 2.0).
2. Maska: SAM 2.1 small z rámika vyreže presný obrys ryby (Apache 2.0).
   Ruky, podložka, tričko a pozadie sú mimo masky.
3. Zarovnanie: os ryby sa otočí do vodorovnej polohy a ryba sa otočí
   hlavou doprava (rovnako ako rám vo foťáku appky).

Výsledok: tesný výrez ryby + maska, pripravené pre features.prepare().
Váhy sa stiahnu z Hugging Face pri prvom použití (spolu ~0,8 GB).
"""

from __future__ import annotations

from dataclasses import dataclass

import cv2
import numpy as np

DETECTOR = "google/owlv2-base-patch16-ensemble"
SEGMENTER = "facebook/sam2.1-hiera-small"
WORK = 1024  # detekcia a maska bežia na zmenšenej fotke

_models: dict = {}


def device() -> str:
    """BRAIN_DEVICE=cuda zapne grafickú kartu (mozog doma); služba ostáva na CPU."""
    import os
    want = os.environ.get("BRAIN_DEVICE", "cpu")
    if want == "cuda":
        import torch
        if torch.cuda.is_available():
            return "cuda"
    return "cpu"


@dataclass
class FishCut:
    image: np.ndarray  # BGR, hlava vpravo, os vodorovne, tesný výrez
    mask: np.ndarray  # uint8 0/255, rovnaký rozmer
    box: tuple[int, int, int, int]  # rámik ryby v pôvodnej fotke
    score: float  # istota detektora
    angle: float  # o koľko stupňov bola ryba otočená
    flipped: bool  # či bola zrkadlená (hlava bola vľavo)
    uncertain: bool = False  # smer hlavy nie je istý


class NoFish(Exception):
    """Na fotke sa nenašla ryba."""


def _load():
    if not _models:
        import torch
        from transformers import (Owlv2ForObjectDetection, Owlv2Processor,
                                  Sam2Model, Sam2Processor)
        _models["dp"] = Owlv2Processor.from_pretrained(DETECTOR)
        dev = device()
        _models["dm"] = Owlv2ForObjectDetection.from_pretrained(DETECTOR).eval().to(dev)
        _models["sp"] = Sam2Processor.from_pretrained(SEGMENTER)
        _models["sm"] = Sam2Model.from_pretrained(SEGMENTER).eval().to(dev)
        _models["dev"] = dev
    return _models


def detect(rgb: np.ndarray) -> tuple[list[float], float]:
    """Rámik najistejšej ryby [x0, y0, x1, y1] v pixeloch rgb."""
    import torch
    m = _load()
    h, w = rgb.shape[:2]
    inputs = m["dp"](text=[["a photo of a fish", "a carp", "a sturgeon"]],
                     images=rgb, return_tensors="pt").to(m["dev"])
    out = m["dm"](**inputs)
    side = max(h, w)  # OWLv2 dopĺňa obrázok na štvorec (vpravo a dole)
    res = m["dp"].post_process_grounded_object_detection(
        out, threshold=0.05,
        target_sizes=torch.tensor([[side, side]], device=m["dev"]))[0]
    if len(res["scores"]) == 0:
        raise NoFish("Na fotke som nenašiel rybu.")
    # Najistejší rámik; pri remíze väčší (celá ryba, nie len hlava).
    boxes = res["boxes"].cpu().numpy()
    scores = res["scores"].cpu().numpy()
    area = (boxes[:, 2] - boxes[:, 0]) * (boxes[:, 3] - boxes[:, 1])
    i = int(np.argmax(scores + 0.05 * area / area.max()))
    x0, y0, x1, y1 = boxes[i]
    return [float(max(0, x0)), float(max(0, y0)), float(min(w, x1)),
            float(min(h, y1))], float(scores[i])


def mask_for(rgb: np.ndarray, box: list[float]) -> np.ndarray:
    m = _load()
    inputs = m["sp"](images=rgb, input_boxes=[[box]], return_tensors="pt").to(m["dev"])
    out = m["sm"](**inputs, multimask_output=False)
    masks = m["sp"].post_process_masks(out.pred_masks.cpu(),
                                       inputs["original_sizes"].cpu())[0]
    mk = masks.reshape(-1, *masks.shape[-2:])[0].numpy().astype(np.uint8)
    # Iba najväčšia súvislá časť (bez odleskov a kúskov pozadia).
    n, lab, stats, _ = cv2.connectedComponentsWithStats(mk)
    if n <= 1:
        raise NoFish("Rybu sa nepodarilo oddeliť od pozadia.")
    big = 1 + int(np.argmax(stats[1:, cv2.CC_STAT_AREA]))
    return np.where(lab == big, 255, 0).astype(np.uint8)


def head_position(img: np.ndarray) -> float:
    """Kde je hlava v zarovnanom výreze: 0 = vľavo, 1 = vpravo.

    Detektor sa opýta na „hlavu ryby“. Na rybách držaných v rukách trafí
    takmer vždy; hodnoty okolo 0,5 znamenajú, že si nie je istý.
    """
    m = _load()
    rgb = cv2.cvtColor(img, cv2.COLOR_BGR2RGB)
    h, w = rgb.shape[:2]
    out = m["dm"](**m["dp"](text=[["the head of a fish"]], images=rgb,
                            return_tensors="pt").to(m["dev"]))
    j = int(out.logits[0, :, 0].argmax())
    return float(out.pred_boxes[0, j, 0]) * max(h, w) / w


def shape_head_score(mask: np.ndarray) -> float:
    """Smer hlavy podľa tvaru masky: > 0 = hlava vpravo, < 0 = vľavo.

    Zarovnaná ryba (os vodorovne). Dva signály:
    - koreň chvosta: pred chvostovou plutvou je telo najužšie, potom sa
      plutva rozšíri; pri hlave sa telo zužuje plynulo až k papuli,
    - ťažisko: hlava a predná časť tela sú mohutnejšie ako zadná.
    Hodnota okolo 0 znamená, že tvar nič nehovorí (napr. zakrytý chvost).
    """
    m = mask > 0
    cols = m.sum(0).astype(np.float32)
    xs = np.nonzero(cols)[0]
    if len(xs) < 20:
        return 0.0
    t = cols[xs[0] : xs[-1] + 1]
    n = len(t)
    t = np.convolve(t, np.ones(max(3, n // 40)) / max(3, n // 40), "same")
    top = float(t.max()) or 1.0

    def dip(prof: np.ndarray) -> float:
        """Ako hlboko klesne hrúbka v pásme 5–35 % od konca a znova stúpne."""
        a, b = int(0.05 * n), int(0.35 * n)
        seg = prof[a:b]
        if len(seg) < 3:
            return 0.0
        k = int(seg.argmin())
        neck = float(seg[k])
        flare = float(prof[: a + k + 1].max())  # plutva za koreňom chvosta
        return max(0.0, flare - neck) / top

    left, right = dip(t), dip(t[::-1])
    w = np.arange(n, dtype=np.float32)
    centroid = float((t * w).sum() / t.sum()) / (n - 1)
    # Koreň chvosta vľavo → hlava vpravo (kladné).
    return float(np.clip(2.0 * (left - right) + 4.0 * (centroid - 0.5), -1, 1))


def align(bgr: np.ndarray, mask: np.ndarray) -> tuple[np.ndarray, np.ndarray, float]:
    """Otočí rybu tak, aby jej os bola vodorovne, a tesne ju vyreže.

    Ľavá a pravá strana fotky sa pritom nevymení (otočenie najviac o 90°).
    """
    ys, xs = np.nonzero(mask)
    pts = np.stack([xs, ys], 1).astype(np.float32)
    mean, vecs = cv2.PCACompute(pts, mean=None)
    vx, vy = vecs[0]
    angle = float(np.degrees(np.arctan2(vy, vx)))
    if angle > 90:
        angle -= 180
    elif angle < -90:
        angle += 180
    h, w = mask.shape
    c = (float(mean[0, 0]), float(mean[0, 1]))
    rot = cv2.getRotationMatrix2D(c, angle, 1.0)
    cos, sin = abs(rot[0, 0]), abs(rot[0, 1])
    nw, nh = int(h * sin + w * cos), int(h * cos + w * sin)
    rot[0, 2] += nw / 2 - c[0]
    rot[1, 2] += nh / 2 - c[1]
    img = cv2.warpAffine(bgr, rot, (nw, nh), flags=cv2.INTER_LINEAR,
                         borderValue=(0, 0, 0))
    mk = cv2.warpAffine(mask, rot, (nw, nh), flags=cv2.INTER_NEAREST)
    x, y, bw, bh = cv2.boundingRect(mk)
    return img[y : y + bh, x : x + bw], mk[y : y + bh, x : x + bw], angle


def cut(bgr: np.ndarray, head_right: bool | None = None) -> FishCut:
    import torch
    with torch.inference_mode():  # platí len pre aktuálne vlákno
        return _cut(bgr, head_right)


def _cut(bgr: np.ndarray, head_right: bool | None) -> FishCut:
    """Celá fotka (BGR) → zarovnaný výrez ryby s maskou, hlava vpravo.

    head_right: kde je hlava na fotke. Appka to vie z boku ryby (pravý bok
    = hlava vpravo, ľavý = vľavo, podľa rámčeka vo foťáku). Ak to nevieme
    (None), rozhodne detektor; pri neistote je FishCut.uncertain = True
    a mozog porovná oba smery.
    """
    h, w = bgr.shape[:2]
    s = WORK / max(h, w)
    small = cv2.resize(bgr, (round(w * s), round(h * s)),
                       interpolation=cv2.INTER_AREA) if s < 1 else bgr
    s = min(s, 1.0)
    rgb = cv2.cvtColor(small, cv2.COLOR_BGR2RGB)
    box, score = detect(rgb)
    mk = mask_for(rgb, box)
    mk = cv2.resize(mk, (w, h), interpolation=cv2.INTER_LINEAR)
    mk = np.where(mk > 127, 255, 0).astype(np.uint8)
    img, mk, angle = align(bgr, mk)
    uncertain = False
    if head_right is None:
        # Detektor hlavy + tvar tela. Na 39 fotkách z brehu: 33 správne,
        # 0 zle, 6 neistých (samotný detektor: 28 / 0 / 11).
        vote = shape_head_score(mk) + 2.0 * (2 * head_position(img) - 1)
        head_right = vote >= 0
        uncertain = abs(vote) < 0.15
    if not head_right:
        img, mk = cv2.flip(img, 1), cv2.flip(mk, 1)
    full_box = tuple(int(v / s) for v in box)
    return FishCut(img, mk, full_box, score, angle, not head_right, uncertain)
