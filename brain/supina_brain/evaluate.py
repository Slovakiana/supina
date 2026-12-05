"""Skúška mozgu na verejnom datasete kaprov (Zenodo 7214419).

Simuluje, ako bude mozog fungovať v appke:

* chronologicky: ryby sa zapíšu v 1. sedení, v ďalších sa rozpoznávajú,
  a každý potvrdený úlovok sa pridá do galérie (mozog sa učí),
* otvorená množina: časť rýb mozog nikdy nevidel a musí povedať
  „nová ryba“ namiesto toho, aby ju zamenil s inou.
"""

from __future__ import annotations

import os
import random
import re
import time
from multiprocessing import Pool
from pathlib import Path

import numpy as np

from . import features as F
from .brain import Brain
from .vocab import Vocabulary

SESSIONS = ["01", "02", "03", "04"]


def load_dataset(root: Path, roi: str) -> dict[str, dict[str, list[str]]]:
    data: dict[str, dict[str, list[str]]] = {}
    for s in SESSIONS:
        d = root / s / roi
        if not d.is_dir():
            continue
        data[s] = {}
        for fish in sorted(os.listdir(d)):
            fid = re.sub(r"^roi(fish)?", "", fish)
            files = sorted(str(p) for p in (d / fish).iterdir() if p.is_file())
            if files:
                data[s][fid] = files
    return data


def _cache_path(cache: Path, path: str) -> Path:
    return cache / (re.sub(r"[^A-Za-z0-9]+", "_", path.split("extracted/")[-1]) + ".npz")


def _extract_one(args: tuple[str, str]) -> tuple[str, F.Features]:
    path, cache = args
    cp = _cache_path(Path(cache), path)
    if cp.exists():
        z = np.load(cp)
        return path, F.Features(z["xy"], z["des"])
    f = F.from_path(path, frame=False)
    np.savez(cp, xy=f.xy, des=f.des)
    return path, f


def extract_all(paths: list[str], cache: Path, procs: int) -> dict[str, F.Features]:
    cache.mkdir(parents=True, exist_ok=True)
    with Pool(procs) as pool:
        return dict(pool.map(_extract_one, [(p, str(cache)) for p in paths],
                             chunksize=4))


_BRAIN: Brain | None = None
_FEATS: dict[str, F.Features] = {}


def _query(path: str):
    d = _BRAIN.identify(_FEATS[path], top=len(_BRAIN.fish_ids))
    return path, [(c.fish_id, c.score) for c in d.candidates]


def run_queries(brain: Brain, feats, paths: list[str], procs: int):
    global _BRAIN, _FEATS
    _BRAIN, _FEATS = brain, feats  # zdieľané s procesmi cez fork
    with Pool(procs) as pool:
        return dict(pool.map(_query, paths, chunksize=2))


def rank_of(true_id: str, ranked: list[tuple[str, int]]) -> int:
    for i, (f, _) in enumerate(ranked):
        if f == true_id:
            return i + 1
    return 10**6  # neprešla ani do užšieho výberu


def evaluate(root: Path, roi: str = "ROI1", per_fish: int = 2,
             procs: int = 4, cache: Path | None = None, seed: int = 0) -> str:
    t0 = time.time()
    data = load_dataset(root, roi)
    cache = cache or root.parent / "cache"
    pick = {s: {f: ps[:per_fish] for f, ps in fish.items()} for s, fish in data.items()}
    paths = sorted({p for fish in pick.values() for ps in fish.values() for p in ps})
    feats = extract_all(paths, cache, procs)
    out = [f"# Šupina Brain – skúška ({roi}, {len(paths)} fotiek, "
           f"{per_fish} na rybu a sedenie)\n"]

    # Slovník sa učí iba z prvého sedenia (čo by appka mala na začiatku).
    vocab = Vocabulary.train([feats[p].des for ps in pick["01"].values() for p in ps])

    # --- 1. chronologicky, uzavretá množina -------------------------------
    brain = Brain(vocab)
    for fid, ps in pick["01"].items():
        brain.add(fid, feats[ps[0]], ps[0])
    out.append("## 1. Chronologicky (galéria rastie s každým potvrdeným úlovkom)\n")
    out.append("| Sedenie | dopytov | top-1 | top-3 | v galérii fotiek |")
    out.append("|---|---|---|---|---|")
    for s in SESSIONS[1:]:
        qs = [(fid, p) for fid, ps in pick[s].items() if fid in brain.fish_ids
              for p in ps]
        res = run_queries(brain, feats, [p for _, p in qs], procs)
        ranks = [rank_of(fid, res[p]) for fid, p in qs]
        r = np.array(ranks)
        out.append(f"| 01→{s} | {len(r)} | {np.mean(r == 1):.1%} | "
                   f"{np.mean(r <= 3):.1%} | {len(brain.records)} |")
        # Rybár potvrdí („To je ona“) → fotka sa pridá k rybe.
        for fid, p in qs:
            brain.add(fid, feats[p], p)
        for fid, ps in pick[s].items():
            if fid not in brain.fish_ids:
                brain.add(fid, feats[ps[0]], ps[0])

    # --- 2. otvorená množina: nové ryby -----------------------------------
    rng = random.Random(seed)
    fish = sorted(set.intersection(*(set(pick[s]) for s in SESSIONS)))
    rng.shuffle(fish)
    n = max(3, len(fish) // 5)
    u_cal, u_test, known = fish[:n], fish[n : 2 * n], fish[2 * n :]

    brain = Brain(vocab)
    for fid in known:
        brain.add(fid, feats[pick["01"][fid][0]], "")
    # Kalibrácia na 2. sedení: známe ryby vs. ryby u_cal, ktoré sú nové.
    qs = [(fid, p) for fid in known + u_cal for p in pick["02"][fid]]
    res = run_queries(brain, feats, [p for _, p in qs], procs)
    genuine = [res[p][0][1] for fid, p in qs if fid in known and res[p]
               and res[p][0][0] == fid]
    impostor = [res[p][0][1] if res[p] else 0 for fid, p in qs if fid in u_cal]
    brain.calibrate(genuine, impostor)
    for fid, p in qs:
        brain.add(fid, feats[p], p)  # potvrdené aj nové (zapísané) ryby

    # Test na 3. sedení: u_test sú nové ryby, ktoré mozog ešte nevidel.
    qs = [(fid, p) for fid in known + u_cal + u_test for p in pick["03"][fid]]
    res = run_queries(brain, feats, [p for _, p in qs], procs)
    ok_known = new_ok = wrong = missed = 0
    n_known = n_new = 0
    for fid, p in qs:
        best = res[p][0] if res[p] else ("", 0)
        accepted = best[1] >= brain.threshold
        if fid in u_test:
            n_new += 1
            new_ok += not accepted
        else:
            n_known += 1
            if accepted and best[0] == fid:
                ok_known += 1
            elif accepted:
                wrong += 1
            else:
                missed += 1
    out.append("\n## 2. Otvorená množina (mozog musí spoznať novú rybu)\n")
    out.append(f"Kalibrácia na 2. sedení: prah = **{brain.threshold:.0f}** "
               f"overených bodov (cudzia ryba: max "
               f"{max(impostor) if impostor else 0}, správna zhoda: medián "
               f"{np.median(genuine) if genuine else 0:.0f}).\n")
    out.append("Test na 3. sedení:\n")
    out.append(f"- známe ryby správne spoznané: **{ok_known}/{n_known}** "
               f"({ok_known / max(1, n_known):.1%})")
    out.append(f"- známe ryby zamenené s inou: {wrong}")
    out.append(f"- známe ryby označené ako nové (rybár vyberie ručne): {missed}")
    out.append(f"- nové ryby správne označené ako nové: **{new_ok}/{n_new}** "
               f"({new_ok / max(1, n_new):.1%})")
    out.append(f"\nČas behu: {time.time() - t0:.0f} s, {procs} procesy.")
    return "\n".join(out)
