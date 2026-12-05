"""Porovnanie hotových neurónových „mozgov“ z Hugging Face na kaproch.

Protokol ako v supina_brain.evaluate: galéria = 1. fotka každej ryby
zo sedenia 01, dopyty = prvé 2 fotky z ďalších sedení. Chronologicky:
po každom sedení sa potvrdené fotky pridajú do galérie (skóre ryby =
najvyššia podobnosť s ktoroukoľvek jej fotkou).

  python3 -I research/neural_bench.py <dataset_root> [ROI1] [model ...]
"""

from __future__ import annotations

import os
import re
import sys
import time

import numpy as np
import torch
import torch.nn.functional as F
from PIL import Image

torch.set_num_threads(4)
MEAN = torch.tensor([0.485, 0.456, 0.406]).view(3, 1, 1)
STD = torch.tensor([0.229, 0.224, 0.225]).view(3, 1, 1)


def to_tensor(img: Image.Image, w: int, h: int) -> torch.Tensor:
    img = img.convert("RGB").resize((w, h), Image.BICUBIC)
    x = torch.from_numpy(np.asarray(img).copy()).permute(2, 0, 1).float() / 255
    return (x - MEAN) / STD


class MiewID:
    name = "MiewID-msv3"

    def __init__(self):
        from transformers import AutoModel
        self.m = AutoModel.from_pretrained("conservationxlabs/miewid-msv3",
                                           trust_remote_code=True).eval()

    def __call__(self, img):
        return self.m(to_tensor(img, 440, 440)[None])[0]


class MegaDescriptor:
    name = "MegaDescriptor-L-384"

    def __init__(self):
        import timm
        self.m = timm.create_model("hf-hub:BVRA/MegaDescriptor-L-384",
                                   pretrained=True, num_classes=0).eval()

    def __call__(self, img):
        return self.m(to_tensor(img, 384, 384)[None])[0]


class DINOv2:
    """CLS + GeM z patchov; zachová pomer strán (násobky 14 px)."""
    name = "DINOv2-base"

    def __init__(self):
        from transformers import AutoModel
        self.m = AutoModel.from_pretrained("facebook/dinov2-base").eval()

    def __call__(self, img):
        w, h = img.size
        H = 224
        W = max(14, round(H * w / h / 14) * 14)
        W = min(W, 14 * 64)
        out = self.m(pixel_values=to_tensor(img, W, H)[None]).last_hidden_state[0]
        cls, patches = out[0], out[1:]
        gem = patches.clamp(min=1e-6).pow(3).mean(0).pow(1 / 3)
        return torch.cat([F.normalize(cls, dim=0), F.normalize(gem, dim=0)])


MODELS = {"miewid": MiewID, "mega": MegaDescriptor, "dinov2": DINOv2}


def load(root: str, roi: str, per_fish: int = 2):
    data = {}
    for s in ["01", "02", "03", "04"]:
        d = os.path.join(root, s, roi)
        data[s] = {}
        for fish in sorted(os.listdir(d)):
            fid = re.sub(r"^roi(fish)?", "", fish)
            fs = sorted(os.listdir(os.path.join(d, fish)))[:per_fish]
            data[s][fid] = [os.path.join(d, fish, f) for f in fs]
    return data


@torch.no_grad()
def embed_all(model, paths):
    out = {}
    for p in paths:
        out[p] = F.normalize(model(Image.open(p)).float(), dim=0).numpy()
    return out


def bench(emb, data):
    gallery = [(fid, emb[ps[0]]) for fid, ps in data["01"].items()]
    rows = []
    for s in ["02", "03", "04"]:
        ids = [g[0] for g in gallery]
        G = np.stack([g[1] for g in gallery])
        r1 = r5 = n = 0
        for fid, ps in data[s].items():
            if fid not in ids:
                continue
            for p in ps:
                sims = G @ emb[p]
                best = {}
                for i, f in enumerate(ids):
                    best[f] = max(best.get(f, -9), sims[i])
                ranked = sorted(best, key=lambda f: -best[f])
                n += 1
                r1 += ranked[0] == fid
                r5 += fid in ranked[:5]
        rows.append((s, r1 / n, r5 / n))
        for fid, ps in data[s].items():
            gallery += [(fid, emb[p]) for p in ps]
    return rows


def main():
    root = sys.argv[1]
    roi = sys.argv[2] if len(sys.argv) > 2 else "ROI1"
    names = sys.argv[3:] or list(MODELS)
    data = load(root, roi)
    paths = sorted({p for s in data.values() for ps in s.values() for p in ps})
    for key in names:
        t = time.time()
        model = MODELS[key]()
        emb = embed_all(model, paths)
        rows = bench(emb, data)
        dt = (time.time() - t) / len(paths)
        cells = " | ".join(f"{a:.1%} / {b:.1%}" for _, a, b in rows)
        print(f"| {model.name} | {cells} | {dt:.2f} s |", flush=True)


if __name__ == "__main__":
    main()
