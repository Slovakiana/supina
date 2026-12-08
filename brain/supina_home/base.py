"""Základ: naučí našu sieť, ako vyzerajú šupiny kaprov, na verejných
fotkách (Zenodo 7654255, Bartúnek & Císař, CC BY 4.0).

30 kaprov, každý odfotený v 4 sedeniach, dve oblasti šupín (ROI1, ROI2).
Sieť sa trénuje od nuly; časť kaprov sa nikdy neukáže pri trénovaní
a na nich sa meria, či sieť spozná rybu z iného sedenia.

Tieto fotky slúžia aj na „pripomínanie“ pri neskoršom učení, aby sieť
nezabudla, čo už vie.
"""

from __future__ import annotations

import json
import re
import zipfile
from pathlib import Path, PurePosixPath

import cv2
import numpy as np
import torch

from . import neural
from .store import Home, now

SOURCE = "https://zenodo.org/records/7654255"
FILE_URL = "https://zenodo.org/api/records/7654255/files/Processed.zip/content"
SESSIONS = ("01", "02", "03", "04")
ZONES = ("ROI1", "ROI2")
SEED = 73


def download(home: Home, progress=print) -> Path:
    target = home.base / "Processed.zip"
    if target.exists() and target.stat().st_size > 700_000_000:
        return target
    import urllib.request
    part = target.with_suffix(".part")
    progress("Sťahujem verejné fotky kaprov zo Zenodo (asi 780 MB)…")
    with urllib.request.urlopen(FILE_URL, timeout=60) as r, open(part, "wb") as f:
        total = int(r.headers.get("Content-Length") or 0)
        got = 0
        while chunk := r.read(1 << 20):
            f.write(chunk)
            got += len(chunk)
            if got % (50 << 20) < (1 << 20):
                progress(f"  {got >> 20} / {total >> 20} MB")
    part.replace(target)
    return target


def prepare(home: Home, zip_path: Path | None = None, progress=print) -> Path:
    """Zip → zaklad/zenodo.npz (dlaždice 128×160 s CLAHE, štítky)."""
    out = home.base / "zenodo.npz"
    if out.exists():
        return out
    zip_path = zip_path or download(home, progress)
    keys, tiles = [], []
    with zipfile.ZipFile(zip_path) as z:
        for item in sorted(z.infolist(), key=lambda i: i.filename):
            p = PurePosixPath(item.filename.replace("\\", "/")).parts
            if len(p) < 4 or item.is_dir() or item.file_size > 8 * 1024 * 1024:
                continue
            s, zone, fid, name = p[-4:]
            if s not in SESSIONS or zone not in ZONES or \
                    not name.lower().endswith((".jpg", ".jpeg", ".png", ".bmp")):
                continue
            key = (zone, s, re.sub(r"^roi(fish)?", "", fid, flags=re.I))
            if key in keys:
                continue
            img = cv2.imdecode(np.frombuffer(z.read(item), np.uint8), cv2.IMREAD_GRAYSCALE)
            if img is None:
                continue
            keys.append(key)
            tiles.append(neural.roi_tiles(img))
    if not keys:
        raise ValueError("V archíve som nenašiel výrezy ROI1/ROI2.")
    k = np.array(keys)
    np.savez_compressed(out, tiles=np.stack(tiles), zone=k[:, 0], session=k[:, 1], fish=k[:, 2])
    # tiles: (N, okná, 128, 160)
    progress(f"Pripravených {len(keys)} výrezov šupín.")
    return out


class Zenodo:
    """Verejné dáta s pevným rozdelením kaprov na učenie / ladenie / test."""

    def __init__(self, npz: Path):
        d = np.load(npz, allow_pickle=False)
        self.tiles, self.zone, self.session, self.fish = d["tiles"], d["zone"], d["session"], d["fish"]
        self.index = {(z, s, f): i for i, (z, s, f) in enumerate(zip(self.zone, self.session, self.fish))}
        ids = sorted({f for f in set(self.fish)
                      if all((z, s, f) in self.index for z in ZONES for s in SESSIONS)})
        if len(ids) < 18:
            raise ValueError("Málo úplných kaprov vo verejných dátach.")
        rng = np.random.default_rng(SEED)
        ids = list(rng.permutation(ids))
        n = len(ids)
        self.split = {"train": ids[:n - 12], "val": ids[n - 12:n - 6], "test": ids[n - 6:]}

    def batch(self, rng, n_fish: int = 8):
        """n_fish kaprov × 4 sedenia, jedna oblasť a okno → štítky podľa kapra."""
        zone = str(rng.choice(ZONES))
        win = int(rng.integers(0, self.tiles.shape[1]))
        group = list(rng.choice(self.split["train"], min(n_fish, len(self.split["train"])), replace=False))
        idx, lab = [], []
        for k, f in enumerate(group):
            for s in SESSIONS:
                idx.append(self.index[(zone, s, f)])
                lab.append(k)
        return self.tiles[idx, win], np.array(lab)

    @torch.inference_mode()
    def evaluate(self, model, part: str, hard: bool = False) -> dict:
        """Galéria = sedenie 01, dopyty = sedenia 02–04 (iný deň, nikdy tá istá fotka).

        hard=True: dopyty sú navyše „o roky neskôr, horším foťákom“ (neural.harden
        s pevným semienkom) – skúška, ktorá sa pri bežnom učení nenasýti tak rýchlo.
        part="held": všetky kapre, ktoré sieť pri učení základu nevidela (ladenie + test).
        """
        group = self.split["val"] + self.split["test"] if part == "held" else self.split[part]
        correct = total = 0
        own, other = [], []
        win = self.tiles.shape[1]

        def emb(z, s, h=False):
            # Všetky okná pásu; podobnosť = priemer cez okná (ako dlaždice boku).
            t = self.tiles[[self.index[(z, s, f)] for f in group]]
            t = t.reshape(-1, *t.shape[2:])
            if h:
                dev = next(model.parameters()).device
                x = neural.harden(neural.to_tensor(t, "cpu"),
                                  torch.Generator().manual_seed(int(s) * 10 + ZONES.index(z)))
                e = torch.nn.functional.normalize(model(x.to(dev)), dim=1).cpu().numpy()
                return e.reshape(len(group), win, -1)
            return neural.embed(model, t).reshape(len(group), win, -1)

        for z in ZONES:
            ref = emb(z, "01")
            for s in SESSIONS[1:]:
                q = emb(z, s, hard)
                sc = np.einsum("awd,bwd->ab", q, ref) / win
                for i in range(len(group)):
                    correct += int(sc[i].argmax() == i)
                    total += 1
                    own.append(float(sc[i, i]))
                    other.append(float(np.delete(sc[i], i).max()))
        return {"top1": correct, "queries": total,
                "own_mean": round(float(np.mean(own)), 4), "other_max_mean": round(float(np.mean(other)), 4)}


def train(home: Home, epochs: int = 30, steps: int = 40, progress=print) -> dict:
    npz = prepare(home, progress=progress)
    data = Zenodo(npz)
    dev = neural.pick_device()
    torch.manual_seed(SEED)
    rng = np.random.default_rng(SEED)
    model = neural.CarpEncoder().to(dev)
    opt = torch.optim.AdamW(model.parameters(), lr=5e-4, weight_decay=0.01)
    best, best_state, history = -1.0, None, []
    initial = data.evaluate(model.eval(), "val")
    for ep in range(epochs):
        model.train()
        losses = []
        for _ in range(steps):
            x, y = data.batch(rng)
            xt = neural.hard_view(neural.to_tensor(x, dev))
            loss = neural.supcon(model(xt), torch.from_numpy(y).to(dev))
            opt.zero_grad()
            loss.backward()
            opt.step()
            losses.append(loss.item())
        val = data.evaluate(model.eval(), "val")
        score = val["top1"] / val["queries"]
        history.append({"epoch": ep + 1, "loss": round(float(np.mean(losses)), 4), "val_top1": val["top1"]})
        home.activity("ucenie", f"Učím sa základ na verejných kaproch – kolo {ep + 1} z {epochs}",
                      ep + 1, epochs)
        home.put("learn_curve", [{"step": h["epoch"], "loss": h["loss"]} for h in history])
        progress(f"  kolo {ep + 1}/{epochs}: strata {np.mean(losses):.3f}, "
                 f"ladenie {val['top1']}/{val['queries']}")
        if score > best:
            best = score
            best_state = {k: v.detach().clone() for k, v in model.state_dict().items()}
    home.idle()
    model.load_state_dict(best_state)
    model.eval()
    test = data.evaluate(model, "test")
    path = home.models / f"zaklad-{now()[:10]}.safetensors"
    sha = neural.save(model, path)
    report = {"kind": "zaklad", "source": SOURCE, "license": "CC BY 4.0",
              "authors": "Bartúnek & Císař", "device": dev, "epochs": epochs,
              "split": {k: len(v) for k, v in data.split.items()},
              "test_fish": data.split["test"],
              "val_before": initial, "val_best": round(best, 4), "test": test,
              "history": history,
              "note": "Štúdiové výrezy šupín, nie fotky z brehu. Terénna presnosť "
                      "sa ukáže až na potvrdených úlovkoch."}
    register(home, path, sha, "zaklad", None, report, activate=home.active_model() is None)
    progress(f"Základ hotový: test {test['top1']}/{test['queries']} (kapre, ktoré sieť nevidela).")
    return {"sha": sha, **report}


def register(home: Home, path: Path, sha: str, kind: str, parent: str | None,
             report: dict, activate: bool) -> None:
    with home.db() as c:
        c.execute("INSERT OR REPLACE INTO models(sha,file,kind,parent,created,status,report) "
                  "VALUES(?,?,?,?,?,?,?)",
                  (sha, path.name, kind, parent, now(), "candidate",
                   json.dumps(report, ensure_ascii=False)))
    home.log("MODEL", sha=sha[:12], typ=kind, status="candidate")
    if activate:
        from .learn import activate as act
        act(home, sha)
