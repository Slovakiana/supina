"""Krok 2: porovnanie základu siete na rovnakých dátach a rovnakom rozdelení.

Dáta: Bartunek & Cisar, Zenodo 7654255 (CC BY 4.0), Processed.zip – výrezy ROI1/ROI2
30 kaprov v 4 sezónach. Rozdelenie identít je to isté ako pri carp-neural-v1
(seed 73: 18 train / 6 val / 6 test). Protokol tiež: galéria = sezóna 01,
dopyty = sezóny 02–04, top-1 na test identitách (36 dopytov na oblasť),
plus kombinácia oboch oblastí (priemer kosínusov).

Modely:
  carp-neural   – dnešný encoder (790eb7…), natrénovaný na train identitách
  dinov2-*      – predtrénovaný DINOv2 bez doučenia (zero-shot)
  dinov2-*-ft   – DINOv2 s doučenými poslednými blokmi a hlavou na train identitách,
                  výber epochy podľa val (test sa pri výbere nepoužíva)

  python brain/lab/benchmark_backbones.py C:/Supina/datasets/zenodo-7654255/Processed.zip
"""
from __future__ import annotations

import copy
import json
import re
import sys
import time
import zipfile
from pathlib import Path, PurePosixPath

import cv2
import numpy as np
import torch
import torch.nn.functional as F
from torch import nn

LAB = Path(__file__).resolve().parent
sys.path.insert(0, str(LAB))
SESSIONS = ("01", "02", "03", "04")
ZONES = ("ROI1", "ROI2")
DIGEST = "790eb7e2ed3d801c88639fe37078d3588cf9e635d5289b7ea441efe84cfdfdc5"
DEV = "cuda" if torch.cuda.is_available() else "cpu"


def load(zip_path: Path) -> dict:
    """Rovnaké kľúče ako train_vision.load, ale z lokálneho ZIP a v plnom rozlíšení."""
    data = {}
    with zipfile.ZipFile(zip_path) as z:
        for item in sorted(z.infolist(), key=lambda i: i.filename):
            p = PurePosixPath(item.filename.replace(chr(92), "/")).parts
            if len(p) < 4 or item.is_dir() or item.file_size > 8 * 1024 * 1024:
                continue
            s, zone, fid, file = p[-4:]
            if s not in SESSIONS or zone not in ZONES or not file.lower().endswith((".jpg", ".jpeg", ".png", ".bmp")):
                continue
            key = (zone, s, re.sub(r"^roi(fish)?", "", fid, flags=re.I))
            if key in data:
                continue
            img = cv2.imdecode(np.frombuffer(z.read(item), np.uint8), cv2.IMREAD_GRAYSCALE)
            if img is None or img.size > 16_000_000:
                continue
            data[key] = img
    return data


def split(data: dict) -> dict:
    rng = np.random.default_rng(73)
    ids = sorted({k[2] for k in data if all((z, s, k[2]) in data for z in ZONES for s in SESSIONS)})
    ids = list(rng.permutation(ids)); n = len(ids)
    return {"train": ids[:n - 12], "val": ids[n - 12:n - 6], "test": ids[n - 6:]}


# ---------- modely ----------

class CarpNeural:
    name = "carp-neural-v1-cont"

    def __init__(self, weights: Path):
        import hashlib
        from safetensors.torch import load as sload
        from train_carp_neural import CarpEncoder
        raw = weights.read_bytes()
        assert hashlib.sha256(raw).hexdigest() == DIGEST, "weights digest mismatch"
        self.m = CarpEncoder(); self.m.load_state_dict(sload(raw), strict=True); self.m.to(DEV).eval()

    @torch.no_grad()
    def embed(self, imgs: list[np.ndarray]) -> torch.Tensor:
        x = torch.tensor(np.stack([cv2.resize(i, (160, 128), interpolation=cv2.INTER_AREA) for i in imgs]),
                         dtype=torch.float32)[:, None].to(DEV) / 255
        return self.m(x)


MEAN = torch.tensor([0.485, 0.456, 0.406]).view(1, 3, 1, 1)
STD = torch.tensor([0.229, 0.224, 0.225]).view(1, 3, 1, 1)


def dino_input(imgs: list[np.ndarray], size=(280, 224)) -> torch.Tensor:
    x = torch.tensor(np.stack([cv2.resize(i, size, interpolation=cv2.INTER_AREA) for i in imgs]),
                     dtype=torch.float32)[:, None].repeat(1, 3, 1, 1) / 255
    return ((x - MEAN) / STD).to(DEV)


class Dino(nn.Module):
    """DINOv2 → [CLS ‖ priemer patchov] → (voliteľná hlava) → L2 normalizácia."""

    def __init__(self, hub: str, head: bool = False):
        super().__init__()
        from transformers import AutoModel
        self.name = hub.split("/")[-1] + ("-ft" if head else "")
        self.backbone = AutoModel.from_pretrained(hub)
        d = self.backbone.config.hidden_size * 2
        self.head = nn.Linear(d, 256) if head else None

    def forward(self, x):
        h = self.backbone(pixel_values=x).last_hidden_state
        z = torch.cat([h[:, 0], h[:, 1:].mean(1)], dim=1)
        if self.head is not None:
            z = self.head(z)
        return F.normalize(z, dim=1)

    @torch.no_grad()
    def embed(self, imgs):
        self.eval()
        out = [self(dino_input(imgs[i:i + 32])) for i in range(0, len(imgs), 32)]
        return torch.cat(out)


# ---------- vyhodnotenie (rovnaký protokol ako train_carp_neural.evaluate) ----------

def evaluate(model, data, group) -> dict:
    per_zone = {}
    for z in ZONES:
        ref = model.embed([data[(z, "01", f)] for f in group])
        per_zone[z] = {s: model.embed([data[(z, s, f)] for f in group]) @ ref.T for s in SESSIONS[1:]}
    res = {}
    for z in ZONES:
        res[z] = float(np.mean([(per_zone[z][s].argmax(1).cpu().numpy() == np.arange(len(group))).mean()
                                for s in SESSIONS[1:]]))
    both = [((per_zone["ROI1"][s] + per_zone["ROI2"][s]) / 2) for s in SESSIONS[1:]]
    res["ROI1+ROI2"] = float(np.mean([(b.argmax(1).cpu().numpy() == np.arange(len(group))).mean() for b in both]))
    # Simulovaná neznáma ryba: najlepšie skóre voči cudzím (bez vlastnej referencie).
    gen, imp = [], []
    for b in both:
        b = b.cpu().numpy()
        gen += list(np.diag(b)); imp += list(np.where(np.eye(len(b), dtype=bool), -9, b).max(1))
    res["genuine_mean"] = float(np.mean(gen)); res["impostor_max_mean"] = float(np.mean(imp))
    res["queries_per_zone"] = len(group) * 3
    return res


def contrastive(z, labels, t=.1):
    logits = z @ z.T / t
    eye = torch.eye(len(z), dtype=torch.bool, device=z.device)
    pos = (labels[:, None] == labels[None, :]) & ~eye
    logp = logits - torch.logsumexp(logits.masked_fill(eye, -torch.inf), dim=1, keepdim=True)
    return -(logp.masked_fill(~pos, 0).sum(1) / pos.sum(1)).mean()


def augment(imgs, rng):
    out = []
    for im in imgs:
        h, w = im.shape
        a = cv2.getRotationMatrix2D((w / 2, h / 2), rng.uniform(-6, 6), rng.uniform(.92, 1.08))
        a[:, 2] += rng.uniform(-.05, .05, 2) * (w, h)
        im = cv2.warpAffine(im, a, (w, h), borderMode=cv2.BORDER_REFLECT)
        im = np.clip(im.astype(np.float32) * rng.uniform(.8, 1.2) + rng.uniform(-15, 15), 0, 255).astype(np.uint8)
        out.append(im)
    return out


def finetune(hub, data, splits, epochs=25, steps=12, unfreeze=2):
    torch.manual_seed(73); rng = np.random.default_rng(73)
    m = Dino(hub, head=True).to(DEV)
    for p in m.backbone.parameters():
        p.requires_grad = False
    for blk in m.backbone.encoder.layer[-unfreeze:]:
        for p in blk.parameters():
            p.requires_grad = True
    for p in m.backbone.layernorm.parameters():
        p.requires_grad = True
    params = [p for p in m.parameters() if p.requires_grad]
    opt = torch.optim.AdamW(params, lr=2e-5, weight_decay=.05)
    best, best_state, hist = -1, None, []
    for ep in range(epochs):
        m.train(); losses = []
        for _ in range(steps):
            z = str(rng.choice(ZONES)); group = list(rng.choice(splits["train"], 8, replace=False))
            keys = [(z, s, f) for f in group for s in rng.choice(SESSIONS, 2, replace=False)]
            x = dino_input(augment([data[k] for k in keys], rng))
            labels = torch.arange(len(group), device=DEV).repeat_interleave(2)
            opt.zero_grad(); loss = contrastive(m(x), labels); loss.backward(); opt.step()
            losses.append(loss.item())
        val = evaluate(m, data, splits["val"])["ROI1+ROI2"]
        hist.append({"epoch": ep + 1, "loss": float(np.mean(losses)), "val_top1": val})
        print(hist[-1], flush=True)
        if val > best:
            best, best_state = val, copy.deepcopy(m.state_dict())
    m.load_state_dict(best_state)
    return m, hist


def main():
    zip_path = Path(sys.argv[1])
    weights = Path(sys.argv[2]) if len(sys.argv) > 2 else Path(r"C:\Supina\models\carp-v1\weights.safetensors")
    t0 = time.time()
    data = load(zip_path); splits = split(data)
    print(f"{len(data)} crops, split sizes", {k: len(v) for k, v in splits.items()}, flush=True)
    report = {"dataset": "Zenodo 7654255 Processed.zip (CC BY 4.0)", "split": splits, "device": DEV,
              "protocol": "gallery session 01; queries 02-04; top-1; identity-disjoint", "models": {}}
    models = [CarpNeural(weights), Dino("facebook/dinov2-small").to(DEV), Dino("facebook/dinov2-base").to(DEV)]
    for m in models:
        report["models"][m.name] = {g: evaluate(m, data, splits[g]) for g in ("val", "test")}
        print(m.name, json.dumps(report["models"][m.name]["test"]), flush=True)
    for hub in ("facebook/dinov2-small", "facebook/dinov2-base"):
        m, hist = finetune(hub, data, splits)
        report["models"][m.name] = {g: evaluate(m, data, splits[g]) for g in ("val", "test")}
        report["models"][m.name]["history"] = hist
        print(m.name, json.dumps(report["models"][m.name]["test"]), flush=True)
        del m; torch.cuda.empty_cache()
    report["seconds"] = round(time.time() - t0)
    out = LAB / "results" / "backbone-benchmark.json"
    out.write_text(json.dumps(report, indent=2))
    print("written", out)


if __name__ == "__main__":
    main()
