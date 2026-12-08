"""Učenie z úlovkov.

1. Samo-učenie: každý úlovok je sám sebe „triedou“. Sieť sa učí, že dve
   rôzne upravené verzie tej istej dlaždice (iné svetlo, posun, rozmazanie,
   odlesk) sú to isté, a iné ryby nie. Netreba vedieť, ktorá ryba je ktorá.
2. Učenie z potvrdení: úlovky, ktoré človek potvrdil ako tú istú rybu,
   majú spoločný štítok. To je najcennejší materiál.
3. Pripomínanie: do každej dávky sa primiešajú verejné kapre zo základu,
   aby sieť nezabudla, čo už vie.

Výsledok je vždy len KANDIDÁT. Porovná sa s aktívnym modelom a nasadí sa
až po schválení človekom (activate).
"""

from __future__ import annotations

import json

import numpy as np
import torch

from . import neural
from .base import Zenodo, register
from .ingest import catch_tiles, embed_missing
from .store import Home, now

HOLDOUT_EVERY = 4  # každá 4. potvrdená ryba sa neučí, len sa na nej meria


def _field(home: Home):
    """Dlaždice úlovkov a štítky (potvrdená ryba alebo samotný úlovok)."""
    catches = home.catches("ok")
    groups = sorted({c["fish"] for c in catches if c["fish"]})
    holdout = set(groups[HOLDOUT_EVERY - 1::HOLDOUT_EVERY]) if len(groups) >= HOLDOUT_EVERY else set()
    rows, tiles = [], []
    for c in catches:
        try:
            t = catch_tiles(home, c)[0]
        except FileNotFoundError:
            continue
        rows.append(c)
        tiles.append(t)
    return rows, (np.stack(tiles) if tiles else np.zeros((0,))), holdout


@torch.inference_mode()
def field_eval(model, rows, tiles, holdout) -> dict:
    """Na potvrdených rybách mimo učenia: je správny partner najpodobnejší?"""
    if not len(rows):
        return {}
    vecs = [neural.embed(model, t) for t in tiles]
    m = neural.similarity_matrix(vecs)
    np.fill_diagonal(m, -2)
    out: dict = {}
    test = [i for i, c in enumerate(rows) if c["fish"] in holdout]
    if test:
        hits, ranks = 0, []
        for i in test:
            mates = [j for j, c in enumerate(rows) if j != i and c["fish"] == rows[i]["fish"]]
            order = list(np.argsort(-m[i]))
            r = min(order.index(j) for j in mates) + 1
            ranks.append(r)
            hits += int(r == 1)
        out["holdout"] = {"queries": len(test), "top1": hits, "mean_rank": round(float(np.mean(ranks)), 2)}
    # Odolnosť: upravená verzia úlovku musí nájsť pôvodný medzi všetkými.
    torch.manual_seed(7)
    pick = list(range(len(rows)))[:200]
    dev = str(next(model.parameters()).device)
    stack = np.stack(vecs)
    hits = 0
    for i in pick:
        x = neural.augment(neural.to_tensor(tiles[i], dev))
        q = model(x).cpu().numpy()
        hits += int(int(np.argmax(neural.similarity_row(q, stack))) == i)
    out["robust"] = {"queries": len(pick), "top1": hits}
    return out


def learn(home: Home, steps: int | None = None, progress=print) -> dict:
    progress = progress or (lambda *_: None)
    act = home.active_model()
    if not act:
        raise RuntimeError("Najprv treba základ: python -m supina_home zaklad")
    dev = neural.pick_device()
    steps = steps or (600 if dev == "cuda" else 150)
    parent = neural.load(home.models / act["file"], dev)
    model = neural.load(home.models / act["file"], dev)
    rows, tiles, holdout = _field(home)
    if len(rows) < 8:
        raise RuntimeError(f"Málo úlovkov na učenie ({len(rows)}), treba aspoň 8.")
    zen = Zenodo(home.base / "zenodo.npz") if (home.base / "zenodo.npz").exists() else None
    labels = []
    for k, c in enumerate(rows):
        labels.append(("f", c["fish"]) if c["fish"] and c["fish"] not in holdout else ("c", c["id"]))
    train_idx = [i for i, c in enumerate(rows) if c["fish"] not in holdout or not c["fish"]]
    lab_id = {l: n for n, l in enumerate(sorted(set(labels[i] for i in train_idx), key=str))}
    n_tiles = tiles.shape[1]
    rng = np.random.default_rng(int(now()[:10].replace("-", "")))
    opt = torch.optim.AdamW(model.parameters(), lr=1.5e-4, weight_decay=0.01)
    by_label: dict[int, list[int]] = {}
    for i in train_idx:
        by_label.setdefault(lab_id[labels[i]], []).append(i)
    multi = [l for l, v in by_label.items() if len(v) > 1]
    losses = []
    model.train()
    for step in range(steps):
        # Dávka: potvrdené ryby (všetky ich úlovky) + náhodné úlovky na samo-učenie.
        chosen: list[int] = []
        for l in rng.permutation(multi)[:4]:
            chosen += by_label[int(l)]
        rest = rng.permutation(train_idx)
        for i in rest:
            if len(chosen) >= 24:
                break
            if i not in chosen:
                chosen.append(int(i))
        pos = rng.integers(0, n_tiles, len(chosen))
        x = np.stack([tiles[i][p] for i, p in zip(chosen, pos)])
        # Ten istý kus tela tej istej ryby = rovnaký štítok.
        y = np.array([lab_id[labels[i]] * 100 + p for i, p in zip(chosen, pos)])
        xt = neural.to_tensor(x, dev)
        xb = torch.cat([neural.augment(xt), neural.augment(xt)])
        yb = torch.from_numpy(np.concatenate([y, y])).to(dev)
        loss = neural.supcon(model(xb), yb)
        if zen is not None:
            zx, zy = zen.batch(rng, 6)
            loss = loss + 0.5 * neural.supcon(model(neural.augment(neural.to_tensor(zx, dev))),
                                              torch.from_numpy(zy).to(dev))
        opt.zero_grad()
        loss.backward()
        opt.step()
        losses.append(loss.item())
        if (step + 1) % max(1, steps // 10) == 0:
            progress(f"  krok {step + 1}/{steps}: strata {np.mean(losses[-20:]):.3f}")
    model.eval()
    parent.eval()
    report = {"kind": "ucenie", "device": dev, "steps": steps, "catches": len(rows),
              "confirmed_fish": len({c['fish'] for c in rows if c['fish']}),
              "holdout_fish": len(holdout), "loss_last": round(float(np.mean(losses[-20:])), 4),
              "field_new": field_eval(model, rows, tiles, holdout),
              "field_old": field_eval(parent, rows, tiles, holdout)}
    if zen is not None:
        report["zenodo_new"] = zen.evaluate(model, "test")
        report["zenodo_old"] = zen.evaluate(parent, "test")
    report["recommend"], report["why"] = judge(report)
    path = home.models / f"ucenie-{now().replace(':', '')[:15]}.safetensors"
    sha = neural.save(model, path)
    register(home, path, sha, "ucenie", act["sha"], report, activate=False)
    home.put("last_learn", {"at": now(), "catches": len(rows),
                            "decisions": decisions_count(home)})
    progress(f"Kandidát {sha[:12]} uložený. Odporúčanie: "
             f"{'NASADIŤ' if report['recommend'] else 'NENASADZOVAŤ'} – {report['why']}")
    return {"sha": sha, **report}


def judge(r: dict) -> tuple[bool, str]:
    """Kandidát je lepší, ak sa nič nezhoršilo a aspoň niečo zlepšilo."""
    better, worse = [], []

    def cmp(name, new, old, higher=True):
        if new is None or old is None:
            return
        if (new > old) if higher else (new < old):
            better.append(name)
        elif (new < old) if higher else (new > old):
            worse.append(name)

    zn, zo = r.get("zenodo_new"), r.get("zenodo_old")
    if zn and zo:
        # tolerancia jedného dopytu (6 kaprov je málo, šum)
        if zn["top1"] < zo["top1"] - 1:
            worse.append("verejné kapre")
        elif zn["top1"] > zo["top1"]:
            better.append("verejné kapre")
    fn, fo = r.get("field_new", {}), r.get("field_old", {})
    if "holdout" in fn and "holdout" in fo:
        cmp("potvrdené ryby (top1)", fn["holdout"]["top1"], fo["holdout"]["top1"])
        cmp("potvrdené ryby (poradie)", fn["holdout"]["mean_rank"], fo["holdout"]["mean_rank"], higher=False)
    if "robust" in fn and "robust" in fo:
        cmp("odolnosť na úlovkoch", fn["robust"]["top1"], fo["robust"]["top1"])
    if worse:
        return False, "zhoršenie: " + ", ".join(worse)
    if better:
        return True, "zlepšenie: " + ", ".join(better)
    return False, "bez merateľného zlepšenia"


def decisions_count(home: Home) -> int:
    with home.db() as c:
        return c.execute("SELECT COUNT(*) FROM pairs WHERE verdict IS NOT NULL").fetchone()[0]


def activate(home: Home, sha: str, progress=print) -> int:
    """Nasadí model (len na pokyn človeka) a prepočíta odtlačky všetkých úlovkov."""
    m = home.model(sha)
    if not m:
        raise ValueError("Neznámy model.")
    if neural.file_sha(home.models / m["file"]) != sha:
        raise ValueError("Súbor modelu nesedí s odtlačkom SHA-256, nenasadím ho.")
    with home.db() as c:
        c.execute("UPDATE models SET status='retired' WHERE status='active'")
        c.execute("UPDATE models SET status='active' WHERE sha=?", (sha,))
    model = neural.load(home.models / m["file"])
    n = embed_missing(home, model, sha)
    home.log("NASADENY", sha=sha[:12], reembedded=n)
    progress(f"Model {sha[:12]} je aktívny, prepočítaných {n} úlovkov.")
    return n


def reject(home: Home, sha: str) -> None:
    with home.db() as c:
        c.execute("UPDATE models SET status='rejected' WHERE sha=? AND status='candidate'", (sha,))
    home.log("ZAMIETNUTY_MODEL", sha=sha[:12])


def report_of(home: Home, sha: str) -> dict:
    m = home.model(sha)
    return json.loads(m["report"]) if m else {}
