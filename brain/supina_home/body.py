"""Rozvinutie tela: každú rybu vyrovná do jednotného obdĺžnika.

Náš nápad, náš kód. Ryba sa za roky zväčší, zhrubne, v rukách sa ohne
a na každej fotke je inak natočená. Šupina však ostáva na tom istom mieste
TELA: napríklad v 60 % dĺžky od koreňa chvosta a v 20 % výšky od chrbta.

Preto výrez ryby (hlava vpravo) prepočítame do súradníc tela:
  u = 0 koreň chvosta … 1 hlava, v = 0 chrbát … 1 brucho.
Obrys tela je hladká krivka cez masku; plutvy, ktoré trčia, a ruky, ktoré
rybu zakrývajú, sú odchýlky a pri hľadaní krivky sa vyhodia.

Dve fotky tej istej ryby potom majú tie isté šupiny na tých istých (u, v).
Cudzia ryba sa na rovnaké miesto tela náhodou trafí len zriedka.
"""

from __future__ import annotations

import cv2
import numpy as np

OUT_W, OUT_H = 800, 300
TAIL = 0.20   # chvostová plutva tvorí asi pätinu dĺžky kapra
HEAD = 0.97
EDGE = 0.08   # pás pri chrbte a bruchu je zaoblený, okraj sa vynechá


def _robust_curve(x: np.ndarray, y: np.ndarray, deg: int = 4) -> np.ndarray:
    ok = ~np.isnan(y)
    keep = ok.copy()
    p = None
    for _ in range(6):
        if keep.sum() <= deg + 2:
            break
        p = np.polyfit(x[keep], y[keep], deg)
        r = y - np.polyval(p, x)
        sd = float(np.std(r[keep])) + 1e-6
        keep = ok & (np.abs(r) < 1.5 * sd)
    if p is None:
        raise ValueError("Obrys ryby sa nedá určiť.")
    return np.polyval(p, x)


def unwarp(img: np.ndarray, mask: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Výrez (hlava vpravo) + maska → rozvinuté telo OUT_W × OUT_H a jeho maska."""
    m = (mask > 127).astype(np.uint8)
    n, lab, st, _ = cv2.connectedComponentsWithStats(m)
    if n < 2:
        raise ValueError("Prázdna maska ryby.")
    m = (lab == 1 + int(np.argmax(st[1:, 4]))).astype(np.uint8)
    cols = np.where(m.any(0))[0]
    x0, x1 = int(cols[0]), int(cols[-1])
    length = max(1, x1 - x0)
    xs = np.arange(x0, x1 + 1)
    sub = m[:, x0:x1 + 1].astype(bool)
    has = sub.any(0)
    top = np.where(has, sub.argmax(0), np.nan).astype(float)
    bot = np.where(has, sub.shape[0] - 1 - sub[::-1].argmax(0), np.nan).astype(float)
    xx = (xs - x0) / length
    t = _robust_curve(xx, top)
    b = _robust_curve(xx, bot)
    u = np.linspace(TAIL * length, HEAD * length, OUT_W)
    v = np.linspace(EDGE, 1 - EDGE, OUT_H)
    tt = np.interp(u, np.arange(len(xs)), t)
    bb = np.interp(u, np.arange(len(xs)), b)
    mapx = np.tile((u + x0)[None, :], (OUT_H, 1)).astype(np.float32)
    mapy = (tt[None, :] + v[:, None] * (bb - tt)[None, :]).astype(np.float32)
    body = cv2.remap(img, mapx, mapy, cv2.INTER_LINEAR, borderValue=0)
    bmask = cv2.remap(m * 255, mapx, mapy, cv2.INTER_NEAREST, borderValue=0)
    return body, bmask
