"""Nočné rozmýšľanie: porovná všetky úlovky medzi sebou a navrhne páry
„možno tá istá ryba“ na potvrdenie človekom.

Dva nezávislé dôkazy:
- geometria šupín (RootSIFT + RANSAC): počet bodov, ktoré sedia na seba.
  Verejné kapre (Zenodo, overenie s kontrolou mierky): tá istá ryba medián 59, cudzie najviac 11.
- neurónová podobnosť (CarpEncoder, dlaždice boku): rýchly hrubý filter
  a druhý názor; jej prah sa nastavuje z overených dát.
"""

from __future__ import annotations

import time

import numpy as np

from supina_brain.features import Features
from supina_brain.verify import inliers

from . import neural
from .store import Home, now, unpack, vec_from

GEO_STRONG = 25
# Verzia geometrického overenia. Keď sa zmení spôsob overenia, staré body
# párov neplatia a mozog ich pri ďalšom rozmýšľaní prepočíta (verdikty ostávajú).
GEO_VERSION = 2  # 2: jeden bod = jeden partner, mierka 0,6–1,6, natočenie do 25°
GEO_MAYBE = 21  # s rezervou nad cudzími rybami (Zenodo max 11); nižšie by zahltilo návrhmi
ALL_LIMIT = 300     # do toľko úlovkov geometria pre všetky páry
TOP_K = 25          # pri väčšej pamäti: geometria len pre najpodobnejších
SIM_MIN_CATCHES = 40  # od koľkých úlovkov smie navrhovať aj neurónová sieť
# Druhé oči na rozvinutom tele (ALIKED + LightGlue, naše overenie „to isté miesto
# na tele“). Skúšobná sada: cudzie ryby najviac 13, zrkadlovka z rôznych rokov 48–161.
DEEP_STRONG = 50
DEEP_MAYBE = 25


def _prints(home: Home) -> dict[int, list[Features]]:
    with home.db() as c:
        rows = c.execute("SELECT catch,variant,data FROM prints ORDER BY catch,variant").fetchall()
    out: dict[int, list[Features]] = {}
    for r in rows:
        d = unpack(r["data"])
        out.setdefault(r["catch"], []).append(Features(d["xy"], d["des"]))
    return out


def _embeddings(home: Home, model_sha: str) -> dict[int, list[np.ndarray]]:
    with home.db() as c:
        rows = c.execute("SELECT catch,variant,vec FROM embeddings WHERE model=? "
                         "ORDER BY catch,variant", (model_sha,)).fetchall()
    out: dict[int, list[np.ndarray]] = {}
    for r in rows:
        out.setdefault(r["catch"], []).append(vec_from(r["vec"]))
    return out


def compatible(a: dict, b: dict) -> bool:
    """Rovnaký bok podľa detektora (len informácia pre človeka)."""
    if a["uncertain"] or b["uncertain"]:
        return True
    return a["side"] == b["side"]


def geometry(pa: list[Features], pb: list[Features]) -> int:
    return max(inliers(x, y) for x in pa for y in pb)


def _deep_prints(home: Home) -> dict[int, list[dict]]:
    from . import deep
    with home.db() as c:
        rows = c.execute("SELECT catch,variant,data FROM deep_prints ORDER BY catch,variant").fetchall()
    out: dict[int, list[dict]] = {}
    for r in rows:
        out.setdefault(r["catch"], []).append(deep.unpack(r["data"]))
    return out


def deep_geometry(pa: list[dict], pb: list[dict]) -> int:
    from . import deep
    return max(deep.score(x, y) for x in pa for y in pb)


def level(geo: int | None, sim: float | None, sim_maybe: float | None,
          deep: int | None = None) -> str:
    if geo is not None and geo >= GEO_STRONG:
        return "silna"
    if deep is not None and deep >= DEEP_STRONG:
        return "silna"
    if geo is not None and geo >= GEO_MAYBE:
        return "mozna"
    if deep is not None and deep >= DEEP_MAYBE:
        return "mozna"
    if sim is not None and sim_maybe is not None and sim >= sim_maybe and (geo or 0) >= 8:
        return "mozna"
    return "nic"


def think(home: Home, progress=None) -> dict:
    t0 = time.time()
    home.activity("rozmyslanie", "Pripravujem porovnanie všetkých úlovkov")
    catches = {c["id"]: c for c in home.catches("ok")}
    ids = sorted(catches)
    act = home.active_model()
    sim_maybe = None
    embs: dict[int, list[np.ndarray]] = {}
    if act:
        embs = _embeddings(home, act["sha"])
    prints = _prints(home)
    from . import deep as deep_mod
    from .ingest import deep_missing
    dprints: dict[int, list[dict]] = {}
    if deep_mod.ready():
        try:
            deep_missing(home)
            dprints = _deep_prints(home)
        except Exception as e:  # noqa: BLE001 – bez druhých očí mozog rozmýšľa ako predtým
            home.log("DRUHE_OCI_CHYBA", reason=str(e) or type(e).__name__)
            dprints = {}
    # Nová verzia druhých očí: staré skóre sa nemaže hneď, len sa prepočíta
    # a prepíše na konci (počas prepočtu ostáva v pamäti posledné známe).
    redo_deep = bool(dprints) and home.get("deep_version") != deep_mod.VERSION
    if home.get("geo_version") != GEO_VERSION:
        with home.db() as c:
            c.execute("UPDATE pairs SET geo=NULL")
        home.put("geo_version", GEO_VERSION)
        home.log("PREPOCET_GEOMETRIE", version=GEO_VERSION)

    # Neurónová podobnosť pre všetky páry naraz (variant 0; zrkadlo zvlášť nižšie).
    sims: dict[tuple[int, int], float] = {}
    have = [i for i in ids if i in embs]
    m = None
    if have:
        idx = {cid: k for k, cid in enumerate(have)}
        m = neural.similarity_matrix([embs[c][0] for c in have])
        if len(have) >= SIM_MIN_CATCHES:
            # Prah z rozdelenia: drvivá väčšina dvojíc sú rôzne ryby, preto
            # neurónový návrh dostane len horných 0,5 % najpodobnejších dvojíc.
            off = m[np.triu_indices(len(have), 1)]
            sim_maybe = float(np.quantile(off, 0.995))
        for a in have:
            for b in have:
                if a < b:
                    s = float(m[idx[a], idx[b]])
                    for va in embs[a]:
                        for vb in embs[b]:
                            if va is not embs[a][0] or vb is not embs[b][0]:
                                s = max(s, neural.similarity(va, vb))
                    sims[(a, b)] = s

    # Ktoré páry overiť geometriou.
    todo: set[tuple[int, int]] = set()
    if len(ids) <= ALL_LIMIT or not sims:
        todo = {(a, b) for i, a in enumerate(ids) for b in ids[i + 1:]}
    else:
        order = np.argsort(-m, axis=1)
        for i, a in enumerate(have):
            near = [have[j] for j in order[i] if j != i][:TOP_K]
            todo.update((min(a, b), max(a, b)) for b in near)
    # Boky sa nefiltrujú: smer hlavy sa môže pomýliť a niektoré foťáky fotku
    # zrkadlia. Geometria šupín je dôkaz sám o sebe (cudzie ryby nemajú 25+ bodov).

    with home.db() as c:
        done = {(r["a"], r["b"]): dict(r) for r in c.execute("SELECT * FROM pairs")}
    new_geo = 0
    stamp = now()
    rows = []
    for k, (a, b) in enumerate(sorted(todo)):
        old = done.get((a, b))
        geo = old["geo"] if old and old["geo"] is not None else None
        if geo is None:
            geo = geometry(prints.get(a, []), prints.get(b, [])) if a in prints and b in prints else 0
            new_geo += 1
        dp = old["deep"] if old and old.get("deep") is not None and not redo_deep else None
        if dp is None and a in dprints and b in dprints:
            try:
                dp = deep_geometry(dprints[a], dprints[b])
            except Exception as e:  # noqa: BLE001
                home.log("DRUHE_OCI_CHYBA", a=a, b=b, reason=str(e) or type(e).__name__)
                dp = 0
        sim = sims.get((a, b))
        rows.append((a, b, geo, sim, act["sha"] if act and sim is not None else None,
                     level(geo, sim, sim_maybe, dp), stamp, dp))
        if k % 20 == 0:
            home.activity("rozmyslanie", f"Porovnávam úlovky {a} a {b}", k, len(todo), a=a, b=b)
        if progress and k % 200 == 0:
            progress(k, len(todo))
    with home.db() as c:
        c.executemany(
            "INSERT INTO pairs(a,b,geo,sim,model,level,computed,deep) VALUES(?,?,?,?,?,?,?,?) "
            "ON CONFLICT(a,b) DO UPDATE SET geo=excluded.geo, sim=excluded.sim, "
            "model=excluded.model, level=excluded.level, computed=excluded.computed, "
            "deep=excluded.deep", rows)
    if redo_deep:
        home.put("deep_version", deep_mod.VERSION)
        home.log("PREPOCET_DRUHYCH_OCI", version=deep_mod.VERSION)
    groups = regroup(home)
    stats = proposal_stats(home)
    home.idle()
    result = {"catches": len(ids), "pairs": len(todo), "new_geometry": new_geo,
              "sim_threshold": None if sim_maybe is None else round(sim_maybe, 4),
              "seconds": round(time.time() - t0, 1), "fish_groups": groups, **stats}
    home.log("ROZMYSLANIE", **result)
    home.put("last_think", {"at": now(), "catches": len(ids)})
    return result


def proposal_stats(home: Home) -> dict:
    with home.db() as c:
        r = c.execute("SELECT "
                      "SUM(level='silna' AND verdict IS NULL), "
                      "SUM(level='mozna' AND verdict IS NULL), "
                      "SUM(verdict='same'), SUM(verdict='different') FROM pairs").fetchone()
    return {"strong_open": r[0] or 0, "maybe_open": r[1] or 0,
            "confirmed_same": r[2] or 0, "confirmed_different": r[3] or 0}


# ---------- skupiny „tá istá ryba“ ----------
def components(home: Home) -> list[set[int]]:
    with home.db() as c:
        same = [(r[0], r[1]) for r in c.execute("SELECT a,b FROM pairs WHERE verdict='same'")]
    parent: dict[int, int] = {}

    def find(x):
        parent.setdefault(x, x)
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    for a, b in same:
        parent[find(a)] = find(b)
    groups: dict[int, set[int]] = {}
    for x in list(parent):
        groups.setdefault(find(x), set()).add(x)
    return [g for g in groups.values() if len(g) > 1]


def regroup(home: Home) -> int:
    """Z potvrdených párov poskladá ryby (A=B a B=C → A, B, C je jedna ryba)."""
    comps = components(home)
    with home.db() as c:
        current = {r["id"]: r["fish"] for r in c.execute("SELECT id,fish FROM catches")}
        used: set[int] = set()
        assign: dict[int, int] = {}
        for g in sorted(comps, key=len, reverse=True):
            olds = [current[x] for x in g if current.get(x) and current[x] not in used]
            fid = max(set(olds), key=olds.count) if olds else None
            if fid is None:
                fid = c.execute("INSERT INTO fish(name,created) VALUES(NULL,?)", (now(),)).lastrowid
            used.add(fid)
            for x in g:
                assign[x] = fid
        c.execute("UPDATE catches SET fish=NULL")
        c.executemany("UPDATE catches SET fish=? WHERE id=?", [(f, x) for x, f in assign.items()])
    return len(comps)


def conflicts(home: Home) -> list[tuple[int, int]]:
    """Páry označené „iná ryba“, hoci cez iné potvrdenia vychádzajú ako tá istá."""
    with home.db() as c:
        fish = {r["id"]: r["fish"] for r in c.execute("SELECT id,fish FROM catches")}
        diff = [(r[0], r[1]) for r in c.execute("SELECT a,b FROM pairs WHERE verdict='different'")]
    return [(a, b) for a, b in diff if fish.get(a) and fish.get(a) == fish.get(b)]


def decide(home: Home, a: int, b: int, verdict: str) -> None:
    if verdict not in ("same", "different", "unsure"):
        raise ValueError("verdict")
    a, b = min(a, b), max(a, b)
    with home.db() as c:
        c.execute("INSERT INTO pairs(a,b,verdict,decided,level) VALUES(?,?,?,?,'nic') "
                  "ON CONFLICT(a,b) DO UPDATE SET verdict=excluded.verdict, decided=excluded.decided",
                  (a, b, verdict, now()))
    regroup(home)
    home.log("ROZHODNUTIE", a=a, b=b, verdict=verdict)


def proposals(home: Home, limit: int = 50) -> list[dict]:
    """Otvorené návrhy, najistejšie prvé; vynechá páry, ktoré už sú jedna ryba."""
    with home.db() as c:
        fish = {r["id"]: r["fish"] for r in c.execute("SELECT id,fish FROM catches")}
        rows = [dict(r) for r in c.execute(
            "SELECT * FROM pairs WHERE verdict IS NULL AND level IN ('silna','mozna') "
            "ORDER BY level='silna' DESC, MAX(COALESCE(geo,0), COALESCE(deep,0)) DESC, sim DESC")]
    out = [r for r in rows if not (fish.get(r["a"]) and fish.get(r["a"]) == fish.get(r["b"]))]
    return out[:limit]
