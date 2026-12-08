"""Vlastná neurónová sieť na šupiny kaprov (CarpEncoder) a dlaždice boku.

Sieť je naša: architektúra z laboratória (brain/lab/train_carp_neural.py),
trénovaná od nuly na našich dátach, bez cudzích predtrénovaných váh.
Z každej dlaždice šupín (128 × 160 px, šedá) urobí 256 čísel.

Bok ryby sa po zarovnaní (hlava vpravo) rozdelí na mriežku dlaždíc
COLS × ROWS. Rovnaká poloha dlaždice = rovnaké miesto na tele ryby,
preto sa porovnávajú dlaždice na zodpovedajúcich miestach (s tolerantným
posunom o jednu dlaždicu).
"""

from __future__ import annotations

import hashlib
from pathlib import Path

import cv2
import numpy as np
import torch
import torch.nn.functional as F
from torch import nn

TILE_H, TILE_W = 128, 160
COLS, ROWS = 4, 2
FLANK_W = 480  # šírka boku pred delením na dlaždice
DIM = 256


class CarpEncoder(nn.Module):
    def __init__(self):
        super().__init__()
        layers = []
        for a, b, stride in [(1, 24, 1), (24, 24, 2), (24, 48, 1), (48, 48, 2),
                             (48, 64, 1), (64, 64, 2)]:
            layers.extend([nn.Conv2d(a, b, 3, stride, 1, bias=False),
                           nn.GroupNorm(8, b), nn.SiLU()])
        self.backbone = nn.Sequential(*layers)
        self.head = nn.Sequential(nn.AdaptiveAvgPool2d((4, 5)), nn.Flatten(),
                                  nn.Linear(1280, DIM))

    def forward(self, x):
        return F.normalize(self.head(self.backbone(x)), dim=1)


def pick_device() -> str:
    return "cuda" if torch.cuda.is_available() else "cpu"


def file_sha(path: str | Path) -> str:
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def load(path: str | Path, device: str | None = None) -> CarpEncoder:
    from safetensors.torch import load_file
    m = CarpEncoder()
    m.load_state_dict(load_file(str(path)), strict=True)
    return m.to(device or pick_device()).eval()


def save(model: CarpEncoder, path: str | Path) -> str:
    from safetensors.torch import save_file
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    state = {k: v.detach().cpu().contiguous() for k, v in model.state_dict().items()}
    save_file(state, str(path))
    return file_sha(path)


# ---------- dlaždice ----------
def tiles(flank_gray: np.ndarray) -> np.ndarray:
    """Šedý bok (už pripravený, CLAHE) → dlaždice (ROWS*COLS, H, W) uint8."""
    h, w = flank_gray.shape
    fh = max(TILE_H, round(h * FLANK_W / w))
    img = cv2.resize(flank_gray, (FLANK_W, fh), interpolation=cv2.INTER_AREA)
    xs = np.linspace(0, FLANK_W - TILE_W, COLS).round().astype(int)
    ys = np.linspace(0, fh - TILE_H, ROWS).round().astype(int)
    return np.stack([img[y:y + TILE_H, x:x + TILE_W] for y in ys for x in xs])


ROI_WINDOWS = 3


def roi_tiles(gray: np.ndarray) -> np.ndarray:
    """Pás šupín z verejnej databázy (napr. 733 × 233) → 3 dlaždice zľava
    doprava s pomerom strán dlaždice, aby sa šupiny nezdeformovali."""
    from supina_brain.features import _clahe
    h, w = gray.shape
    ww = min(w, round(h * TILE_W / TILE_H))
    xs = np.linspace(0, w - ww, ROI_WINDOWS).round().astype(int)
    return np.stack([_clahe.apply(cv2.resize(gray[:, x:x + ww], (TILE_W, TILE_H),
                                             interpolation=cv2.INTER_AREA)) for x in xs])


def to_tensor(arr: np.ndarray, device: str) -> torch.Tensor:
    return torch.from_numpy(np.ascontiguousarray(arr)).float().unsqueeze(1).to(device) / 255


@torch.inference_mode()
def embed(model: CarpEncoder, tile_stack: np.ndarray) -> np.ndarray:
    dev = next(model.parameters()).device
    return model(to_tensor(tile_stack, str(dev))).cpu().numpy().astype(np.float32)


def similarity(a: np.ndarray, b: np.ndarray) -> float:
    """Podobnosť dvoch rýb: pre každú dlaždicu A najlepšia zhoda v B
    na rovnakom alebo susednom mieste; priemer cez dlaždice."""
    s = a @ b.T  # (n, n)
    n = len(a)
    best = []
    for i in range(n):
        ri, ci = divmod(i, COLS)
        cand = [j for j in range(n)
                if abs(j // COLS - ri) <= 1 and abs(j % COLS - ci) <= 1]
        best.append(max(s[i, j] for j in cand))
    return float(np.mean(best))


def _neigh(t: int) -> np.ndarray:
    i = np.arange(t)
    return (np.abs(i[:, None] // COLS - i[None, :] // COLS) <= 1) & \
        (np.abs(i[:, None] % COLS - i[None, :] % COLS) <= 1)


def similarity_row(q: np.ndarray, stack: np.ndarray) -> np.ndarray:
    """Jeden úlovok (T, D) proti mnohým (N, T, D)."""
    full = np.einsum("td,nsd->nts", q, stack)
    return np.where(_neigh(len(q))[None], full, -2.0).max(axis=2).mean(axis=1)


def similarity_matrix(vecs: list[np.ndarray]) -> np.ndarray:
    """Všetky páry naraz (rýchle aj pre tisíce úlovkov)."""
    n = len(vecs)
    if n == 0:
        return np.zeros((0, 0), np.float32)
    v = np.stack(vecs).astype(np.float32)  # (N, T, D)
    t = v.shape[1]
    neigh = np.zeros((t, t), bool)
    for i in range(t):
        for j in range(t):
            neigh[i, j] = abs(i // COLS - j // COLS) <= 1 and abs(i % COLS - j % COLS) <= 1
    flat = v.reshape(n * t, -1)
    out = np.empty((n, n), np.float32)
    step = 128  # po blokoch, aby to zvládlo aj tisíce úlovkov
    for s in range(0, n, step):
        e = min(n, s + step)
        full = (v[s:e].reshape((e - s) * t, -1) @ flat.T).reshape(e - s, t, n, t)
        masked = np.where(neigh[None, :, None, :], full, -2.0)
        out[s:e] = masked.max(axis=3).mean(axis=1)
    np.fill_diagonal(out, 1.0)
    return out


def augment(x: torch.Tensor) -> torch.Tensor:
    """Malé posuny, natočenie, svetlo, rozmazanie a odlesky ako pri vode."""
    n = len(x)
    a = torch.eye(2, 3, device=x.device).repeat(n, 1, 1)
    a[:, :, :2] += torch.randn(n, 2, 2, device=x.device) * 0.05
    a[:, :, 2] = (torch.rand(n, 2, device=x.device) - 0.5) * 0.16
    x = F.grid_sample(x, F.affine_grid(a, x.shape, align_corners=False),
                      padding_mode="reflection", align_corners=False)
    x = x * (0.75 + 0.5 * torch.rand(n, 1, 1, 1, device=x.device)) \
        + (torch.rand(n, 1, 1, 1, device=x.device) - 0.5) * 0.16
    blur = torch.rand(n, device=x.device) < 0.3
    if blur.any():
        k = torch.tensor([1., 4., 6., 4., 1.], device=x.device)
        k = (k[:, None] * k[None, :]) / 256
        x[blur] = F.conv2d(F.pad(x[blur], (2, 2, 2, 2), mode="reflect"), k[None, None])
    glare = torch.rand(n, device=x.device) < 0.25
    if glare.any():
        h, w = x.shape[-2:]
        yy = torch.linspace(-1, 1, h, device=x.device)[:, None]
        xx = torch.linspace(-1, 1, w, device=x.device)[None, :]
        c = torch.rand(int(glare.sum()), 2, device=x.device) * 2 - 1
        spot = torch.exp(-((yy[None] - c[:, 0, None, None]) ** 2
                           + (xx[None] - c[:, 1, None, None]) ** 2) / 0.05)
        x[glare] = x[glare] + 0.5 * spot[:, None]
    return x.clamp(0, 1)


def harden(x: torch.Tensor, gen: torch.Generator | None = None) -> torch.Tensor:
    """Ťažké prípady bez nových fotiek: tá istá ryba o roky neskôr, iným foťákom.

    Rast (ryba zhrubne viac, než sa predĺži), malé rozlíšenie (stará alebo
    zmenšená fotka zo siete), nočný blesk, iná expozícia a stlačenie.
    So `gen` je výsledok vždy rovnaký (na skúšky), bez neho náhodný (na učenie).
    """
    n, _, h, w = x.shape
    dev = x.device

    def rnd(*s):
        return torch.rand(*s, generator=gen, device="cpu").to(dev)

    # rast: zväčšenie do výšky 1,0–1,2× oproti dĺžke + mierne skosenie
    a = torch.zeros(n, 2, 3, device=dev)
    a[:, 0, 0] = 1.0
    a[:, 1, 1] = 1 / (1.0 + 0.2 * rnd(n))
    a[:, 0, 1] = (rnd(n) - 0.5) * 0.1
    a[:, :, 2] = (rnd(n, 2) - 0.5) * 0.1
    x = F.grid_sample(x, F.affine_grid(a, x.shape, align_corners=False),
                      padding_mode="reflection", align_corners=False)
    # malé rozlíšenie: zmenšiť na 30–70 % a späť
    out = torch.empty_like(x)
    f = 0.3 + 0.4 * rnd(n)
    for i in range(n):
        s = (max(8, int(h * f[i])), max(8, int(w * f[i])))
        out[i] = F.interpolate(F.interpolate(x[i:i + 1], size=s, mode="area"),
                               size=(h, w), mode="bilinear", align_corners=False)[0]
    x = out
    # expozícia (gama) a kontrast
    x = x.clamp(1e-4, 1) ** (0.6 + 0.9 * rnd(n, 1, 1, 1))
    x = (x - 0.5) * (0.7 + 0.5 * rnd(n, 1, 1, 1)) + 0.5
    # nočný blesk: veľká svetlá škvrna
    yy = torch.linspace(-1, 1, h, device=dev)[:, None]
    xx = torch.linspace(-1, 1, w, device=dev)[None, :]
    c = rnd(n, 2) * 2 - 1
    spot = torch.exp(-((yy[None] - c[:, 0, None, None]) ** 2
                       + (xx[None] - c[:, 1, None, None]) ** 2) / (0.1 + 0.4 * rnd(n, 1, 1)))
    x = x + (0.15 + 0.35 * rnd(n, 1, 1, 1)) * spot[:, None] * (rnd(n, 1, 1, 1) < 0.6)
    # šum stlačenia
    noise = torch.randn(x.shape, generator=gen, device="cpu").to(dev)
    x = x + noise * (0.01 + 0.03 * rnd(n, 1, 1, 1))
    return x.clamp(0, 1)


HARD_SHARE = 0.5  # podiel dlaždíc, ktoré sa pri učení „zostarnú“ (harden)


def hard_view(x: torch.Tensor) -> torch.Tensor:
    """Druhý pohľad pri učení: bežná úprava a časť dlaždíc navyše ako ťažký prípad."""
    x = augment(x)
    pick = torch.rand(len(x), device=x.device) < HARD_SHARE
    if pick.any():
        x[pick] = harden(x[pick])
    return x


def supcon(z: torch.Tensor, labels: torch.Tensor, temp: float = 0.1) -> torch.Tensor:
    """Supervised contrastive: rovnaký štítok = priťahuj, iný = odpudzuj."""
    logits = z @ z.T / temp
    eye = torch.eye(len(z), dtype=torch.bool, device=z.device)
    pos = (labels[:, None] == labels[None, :]) & ~eye
    logp = logits - torch.logsumexp(logits.masked_fill(eye, -torch.inf), dim=1, keepdim=True)
    has = pos.sum(1) > 0
    return -(logp.masked_fill(~pos, 0).sum(1)[has] / pos.sum(1)[has]).mean()
