"""Nástroj na označovanie fotiek pre mozog.

  python -m supina_brain label <priečinok_s_fotkami> [--out <priečinok>]

1. Každú fotku vyreže (segment.cut) a spočíta odtlačok šupín.
2. Porovná každú dvojicu fotiek (geometricky overené body).
3. Fotky, ktoré sa zhodujú, zoskupí do navrhnutých rýb.
4. Zapíše `report.html` (náhľady skupín so skóre) a `labels.csv`.

V `labels.csv` oprav stĺpec `fish` (rovnaké meno = rovnaká ryba,
prázdne = vynechať) a spusti príkaz znova: z tvojich označení
sa prepočíta prah mozgu (`calibration.json`).

Fotky a výstup nikdy nedávaj do gitu: sú na nich ľudia.
"""

from __future__ import annotations

import csv
import html
import json
from dataclasses import dataclass
from itertools import combinations
from pathlib import Path

import cv2
import numpy as np

from .brain import Brain
from .features import Features, extract, prepare
from .verify import inliers

MIN_THRESHOLD = 12.0  # poistka pri malej vzorke
MIN_IMPOSTORS = 50
PHOTO_EXT = {".jpg", ".jpeg", ".png", ".webp", ".heic"}


@dataclass
class Item:
    name: str  # meno súboru (kľúč v labels.csv)
    feats: list[Features]  # 1 alebo 2 varianty (pri neistom smere hlavy)
    thumb: str | None  # relatívna cesta k náhľadu výrezu
    error: str | None = None


def _load_or_cut(path: Path, cache: Path, head_right: bool | None) -> Item:
    npz = cache / f"{path.name}.npz"
    thumb = cache / f"{path.name}.cut.jpg"
    rel = f"{cache.name}/{thumb.name}"
    if npz.exists():
        d = np.load(npz)
        n = int(d["n"])
        feats = [Features(d[f"xy{i}"], d[f"des{i}"]) for i in range(n)]
        return Item(path.name, feats, rel if thumb.exists() else None)
    from . import segment
    img = cv2.imread(str(path), cv2.IMREAD_COLOR)
    if img is None:
        return Item(path.name, [], None, "neviem načítať")
    try:
        c = segment.cut(img, head_right)
    except segment.NoFish:
        return Item(path.name, [], None, "nenašla sa ryba")
    feats = [extract(*prepare(c.image, c.mask))]
    if c.uncertain:
        feats.append(extract(*prepare(cv2.flip(c.image, 1), cv2.flip(c.mask, 1))))
    np.savez_compressed(
        npz, n=len(feats),
        **{f"xy{i}": f.xy for i, f in enumerate(feats)},
        **{f"des{i}": f.des for i, f in enumerate(feats)},
    )
    small = c.image.copy()
    small[c.mask == 0] = (small[c.mask == 0] * 0.35).astype(np.uint8)
    s = 360 / max(small.shape[:2])
    cv2.imwrite(str(thumb), cv2.resize(small, None, fx=s, fy=s),
                [cv2.IMWRITE_JPEG_QUALITY, 80])
    return Item(path.name, feats, rel)


def _score(a: Item, b: Item) -> int:
    if not a.feats or not b.feats:
        return 0
    return max(inliers(x, y) for x in a.feats for y in b.feats)


def _groups(n: int, scores: dict[tuple[int, int], int], thr: float) -> list[list[int]]:
    parent = list(range(n))

    def find(i: int) -> int:
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    for (i, j), s in scores.items():
        if s >= thr:
            parent[find(i)] = find(j)
    out: dict[int, list[int]] = {}
    for i in range(n):
        out.setdefault(find(i), []).append(i)
    return sorted(out.values(), key=lambda g: (-len(g), g[0]))


def _read_labels(path: Path) -> dict[str, str]:
    if not path.exists():
        return {}
    with path.open(encoding="utf-8") as f:
        return {r["photo"]: r["fish"].strip() for r in csv.DictReader(f)}


def calibration(items: list[Item], scores: dict[tuple[int, int], int],
                labels: dict[str, str]) -> dict | None:
    """Prah z označení: najlepšie skóre k vlastnej a k cudzej rybe."""
    idx = [i for i, it in enumerate(items) if labels.get(it.name) and it.feats]
    if len(idx) < 3:
        return None
    genuine, impostor = [], []
    for i in idx:
        same = [scores[tuple(sorted((i, j)))] for j in idx
                if j != i and labels[items[j].name] == labels[items[i].name]]
        other = [scores[tuple(sorted((i, j)))] for j in idx
                 if labels[items[j].name] != labels[items[i].name]]
        if same:
            genuine.append(max(same))
        if other:
            impostor.append(max(other))
    b = Brain()
    b.calibrate(genuine, impostor)
    few = len(impostor) < MIN_IMPOSTORS
    if few:
        # Málo cudzích dvojíc: prah by bol náhodne nízky, drž poistku.
        b.threshold = max(b.threshold, MIN_THRESHOLD)
        if genuine:
            b.slope = 3.0 / max(1.0, float(np.median(genuine)) - b.threshold)
    miss = sum(g < b.threshold for g in genuine)
    return {
        "threshold": b.threshold,
        "slope": round(b.slope, 4),
        "photos": len(idx),
        "fish": len({labels[items[i].name] for i in idx}),
        "genuine": sorted(genuine),
        "impostor": sorted(impostor),
        "missed_matches": miss,
        "note": ("Málo označených rôznych rýb; prah držím aspoň na "
                 f"{MIN_THRESHOLD:g}. Označ viac rýb pre presnejší prah."
                 if few else
                 "Prah: cudzia ryba prejde najviac v 2 % prípadov. "
                 "Nastav ho v službe (Brain.threshold/slope)."),
    }


def _html(items: list[Item], groups: list[list[int]],
          scores: dict[tuple[int, int], int], thr: float,
          labels: dict[str, str], cal: dict | None) -> str:
    e = html.escape
    parts = [
        "<!DOCTYPE html><html lang='sk'><meta charset='utf-8'>",
        "<title>Šupina – označovanie</title><style>",
        "body{font-family:system-ui,sans-serif;margin:24px;background:#0b1f1b;color:#eee}",
        "h2{margin-top:32px;color:#f2b33d}.g{display:flex;flex-wrap:wrap;gap:12px}",
        ".c{background:#16302a;border-radius:10px;padding:8px;width:240px}",
        ".c img{width:100%;border-radius:6px}.s{font-size:12px;color:#aaa}",
        ".err{color:#f77}code{color:#f2b33d}table{border-collapse:collapse}",
        "td{padding:2px 8px}</style>",
        "<h1>Šupina – navrhnuté skupiny</h1>",
        f"<p>Prah zhody: <b>{thr:g}</b> bodov. Fotky v jednej skupine mozog "
        "považuje za tú istú rybu. Oprav stĺpec <code>fish</code> v "
        "<code>labels.csv</code> a spusti príkaz znova.</p>",
    ]
    if cal:
        parts.append(
            f"<p>Z tvojich označení ({cal['photos']} fotiek, {cal['fish']} rýb): "
            f"odporúčaný prah <b>{cal['threshold']:g}</b>, sklon "
            f"{cal['slope']}, nespoznané zhody: {cal['missed_matches']}.</p>")
    for k, g in enumerate(groups, 1):
        title = f"Ryba {k}" if len(g) > 1 else f"Samostatná fotka {k}"
        parts.append(f"<h2>{title} ({len(g)})</h2><div class='g'>")
        for i in g:
            it = items[i]
            near = sorted(((scores[tuple(sorted((i, j)))], j)
                           for j in range(len(items)) if j != i), reverse=True)[:3]
            lab = labels.get(it.name, "")
            parts.append("<div class='c'>")
            if it.thumb:
                parts.append(f"<img src='{e(it.thumb)}' loading='lazy'>")
            parts.append(f"<div><b>{e(it.name)}</b></div>")
            if lab:
                parts.append(f"<div class='s'>označené: {e(lab)}</div>")
            if it.error:
                parts.append(f"<div class='err'>{e(it.error)}</div>")
            parts.append("<table class='s'>" + "".join(
                f"<tr><td>{e(items[j].name)}</td><td>{s}</td></tr>"
                for s, j in near) + "</table></div>")
        parts.append("</div>")
    return "\n".join(parts)


def run(folder: Path, out: Path | None = None, threshold: float = 15,
        head: str = "auto") -> Path:
    """head: smer hlavy na fotkách (right/left), auto = odhadni."""
    head_right = {"right": True, "left": False}.get(head)
    out = out or folder / "supina-label"
    cache = out / f"cache-{head}"
    cache.mkdir(parents=True, exist_ok=True)
    paths = sorted(p for p in folder.iterdir()
                   if p.is_file() and p.suffix.lower() in PHOTO_EXT)
    items = []
    for k, p in enumerate(paths, 1):
        print(f"[{k}/{len(paths)}] {p.name}", flush=True)
        items.append(_load_or_cut(p, cache, head_right))
    scores = {(i, j): _score(items[i], items[j])
              for i, j in combinations(range(len(items)), 2)}
    groups = _groups(len(items), scores, threshold)

    labels_path = out / "labels.csv"
    labels = _read_labels(labels_path)
    cal = calibration(items, scores, labels)
    if cal:
        (out / "calibration.json").write_text(
            json.dumps(cal, ensure_ascii=False, indent=2), encoding="utf-8")
    if not labels:
        # Prvé spustenie: predvyplň návrh skupín.
        with labels_path.open("w", newline="", encoding="utf-8") as f:
            w = csv.writer(f)
            w.writerow(["photo", "fish", "suggested"])
            for k, g in enumerate(groups, 1):
                for i in g:
                    if items[i].feats:
                        w.writerow([items[i].name, f"ryba_{k:02d}", f"ryba_{k:02d}"])
    (out / "report.html").write_text(
        _html(items, groups, scores, threshold, labels, cal), encoding="utf-8")
    with (out / "pairs.csv").open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["a", "b", "inliers"])
        for (i, j), s in sorted(scores.items(), key=lambda x: -x[1]):
            w.writerow([items[i].name, items[j].name, s])
    print(f"{len(items)} fotiek, {sum(len(g) > 1 for g in groups)} skupín "
          f"→ {out / 'report.html'}")
    if cal:
        print(f"Kalibrácia: prah {cal['threshold']:g}, sklon {cal['slope']}")
    return out
