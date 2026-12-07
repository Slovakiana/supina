"""Lokálna tréningová sada mozgu (krok 1: zber dát z appky).

Identita ryby v appke vzniká ľudským rozhodnutím: rybár pri uložení úlovku
vyberie „To je ona“ alebo „Nová ryba“ a úlovok dostane `fish_id`. Mozog tieto
úlovky vidí pri každom hľadaní (galéria revíru) a pri `/enroll` – vždy s tokenom
rybára, takže iba to, čo mu dovolí RLS. Odtiaľ sa sem zapisujú:

- iba verejné úlovky (`visibility = 'public'`); súkromné sa nezbierajú,
- originál fotky (podľa SHA-256), zarovnaný výrez ryby a maska (PNG),
- záznam v SQLite: úlovok → ryba, druh, revír, bok, kvalita.

Fotky bez rozpoznateľnej ryby sa označia ako nepoužiteľné a do tréningu nejdú.
Zmazaný úlovok (fotka vráti 404) sa zo sady odstráni aj so súbormi.

Zapína sa premennou BRAIN_DATASET_DIR. Stav: `python -m service.dataset`.
"""
from __future__ import annotations

import hashlib
import json
import logging
import os
import sqlite3
import threading
import time
from pathlib import Path

import cv2
import numpy as np

log = logging.getLogger("supina-brain.dataset")
_lock = threading.Lock()

SCHEMA = """
create table if not exists observations(
  catch_id text primary key,
  fish_id text not null,
  species text,
  water_id text,
  side text not null check(side in ('left','right')),
  photo_path text not null,
  photo_sha256 text,
  status text not null check(status in ('usable','unusable')),
  reason text,
  points integer,
  rois text,
  first_seen real not null,
  last_seen real not null
);
create index if not exists observations_fish on observations(fish_id);
create table if not exists events(
  at real not null, catch_id text, event text not null, detail text
);
"""


def root() -> Path | None:
    d = os.environ.get("BRAIN_DATASET_DIR")
    return Path(d) if d else None


def enabled() -> bool:
    return root() is not None


def _db() -> sqlite3.Connection:
    r = root()
    r.mkdir(parents=True, exist_ok=True)
    con = sqlite3.connect(r / "dataset.db", timeout=10)
    con.executescript(SCHEMA)
    return con


def _event(con, catch_id, event, detail=""):
    con.execute("insert into events values(?,?,?,?)", (time.time(), catch_id, event, detail[:300]))


def collectible(row: dict) -> bool:
    """Do sady patria iba verejné úlovky s fotkou, rybou a známym bokom."""
    return (enabled() and row.get("visibility") == "public" and bool(row.get("fish_id"))
            and bool(row.get("photo_path")) and row.get("side") in ("left", "right"))


def _meta(row: dict) -> tuple[str | None, str | None]:
    fish = row.get("fish") or {}
    return fish.get("species"), fish.get("water_id")


def known(row: dict) -> bool:
    """Má sada tento úlovok s rovnakou fotkou a rybou? (Inak treba fotku stiahnuť.)"""
    if not collectible(row):
        return True
    with _lock:
        con = _db()
        try:
            hit = con.execute("select fish_id, photo_path from observations where catch_id=?",
                              (row["id"],)).fetchone()
            if hit and (hit[0], hit[1]) == (row["fish_id"], row["photo_path"]):
                con.execute("update observations set last_seen=? where catch_id=?", (time.time(), row["id"]))
                con.commit()
                return True
            return False
        finally:
            con.close()


def _write_png(path: Path, img: np.ndarray) -> None:
    ok, buf = cv2.imencode(".png", img)
    if not ok:
        raise ValueError("PNG encode failed")
    tmp = path.with_suffix(".tmp")
    tmp.write_bytes(buf.tobytes())
    os.replace(tmp, path)


def record(row: dict, data: bytes, cut=None, points: int = 0, rois: list[str] | None = None,
           unusable_reason: str | None = None) -> None:
    """Zapíše úlovok do sady. Chyba zápisu nikdy nezhodí rozpoznávanie."""
    if not collectible(row):
        return
    try:
        r = root()
        sha = hashlib.sha256(data).hexdigest()
        photos, flanks = r / "photos", r / "flanks"
        photos.mkdir(parents=True, exist_ok=True)
        flanks.mkdir(parents=True, exist_ok=True)
        ext = ".png" if data[:8] == b"\x89PNG\r\n\x1a\n" else ".webp" if data[8:12] == b"WEBP" else ".jpg"
        target = photos / f"{sha}{ext}"
        if not target.exists():
            tmp = target.with_suffix(".tmp")
            tmp.write_bytes(data)
            os.replace(tmp, target)
        usable = unusable_reason is None and cut is not None
        if usable:
            _write_png(flanks / f"{row['id']}.png", cut.image)
            _write_png(flanks / f"{row['id']}.mask.png", cut.mask)
        species, water = _meta(row)
        now = time.time()
        with _lock:
            con = _db()
            try:
                old = con.execute("select fish_id from observations where catch_id=?", (row["id"],)).fetchone()
                con.execute(
                    "insert into observations values(?,?,?,?,?,?,?,?,?,?,?,?,?) on conflict(catch_id) do update set "
                    "fish_id=excluded.fish_id, species=excluded.species, water_id=excluded.water_id, side=excluded.side, "
                    "photo_path=excluded.photo_path, photo_sha256=excluded.photo_sha256, status=excluded.status, "
                    "reason=excluded.reason, points=excluded.points, rois=excluded.rois, last_seen=excluded.last_seen",
                    (row["id"], row["fish_id"], species, water, row["side"], row["photo_path"], sha,
                     "usable" if usable else "unusable", unusable_reason, int(points),
                     json.dumps(sorted(rois or [])), now, now))
                if old is None:
                    _event(con, row["id"], "added", "usable" if usable else f"unusable: {unusable_reason}")
                elif old[0] != row["fish_id"]:
                    _event(con, row["id"], "relabeled", f"{old[0]} -> {row['fish_id']}")
                con.commit()
            finally:
                con.close()
    except Exception as e:  # noqa: BLE001
        log.warning("dataset record %s: %r", row.get("id"), e)


def forget(catch_id: str) -> None:
    """Úlovok bol zmazaný alebo už nie je verejný: odstráň ho aj so súbormi."""
    if not enabled():
        return
    try:
        r = root()
        with _lock:
            con = _db()
            try:
                hit = con.execute("select photo_sha256 from observations where catch_id=?", (catch_id,)).fetchone()
                if not hit:
                    return
                con.execute("delete from observations where catch_id=?", (catch_id,))
                shared = hit[0] and con.execute("select 1 from observations where photo_sha256=?", (hit[0],)).fetchone()
                _event(con, catch_id, "removed")
                con.commit()
            finally:
                con.close()
        for p in (r / "flanks" / f"{catch_id}.png", r / "flanks" / f"{catch_id}.mask.png"):
            p.unlink(missing_ok=True)
        if hit[0] and not shared:
            for p in (r / "photos").glob(f"{hit[0]}.*"):
                p.unlink(missing_ok=True)
    except Exception as e:  # noqa: BLE001
        log.warning("dataset forget %s: %r", catch_id, e)


def summary() -> dict:
    if not enabled():
        return {"enabled": False}
    with _lock:
        con = _db()
        try:
            q = lambda s: con.execute(s).fetchone()[0]  # noqa: E731
            usable = "status='usable'"
            per_side = con.execute(
                f"select count(*) from (select fish_id, side from observations where {usable} "
                "group by fish_id, side having count(*)>=2)").fetchone()[0]
            return {
                "enabled": True,
                "observations": q("select count(*) from observations"),
                "usable": q(f"select count(*) from observations where {usable}"),
                "unusable": q("select count(*) from observations where status='unusable'"),
                "fish": q(f"select count(distinct fish_id) from observations where {usable}"),
                "recaptured_fish_same_side": per_side,
                "species": dict(con.execute(
                    f"select coalesce(species,'?'), count(*) from observations where {usable} group by 1").fetchall()),
                "last_events": [dict(zip(("at", "catch_id", "event", "detail"), e)) for e in con.execute(
                    "select * from events order by at desc limit 10").fetchall()],
            }
        finally:
            con.close()


def backfill(rows_json: Path) -> None:
    """Jednorazové doplnenie z exportu úlovkov (JSON zoznam riadkov ako z galérie).

    Fotky sa sťahujú z verejného bucketu tou istou cestou ako v službe.
    """
    from service import app as svc
    from service import neural as N
    rows = json.loads(rows_json.read_text(encoding="utf-8"))
    for i, r in enumerate(rows, 1):
        species = (r.get("fish") or {}).get("species") or ""
        _, _, state = svc._gallery_entry_status(r, svc.SUPABASE_KEY, neural=N.is_carp(species))
        print(f"{i}/{len(rows)} {r['id']} {species} {r['side']}: {state}")


if __name__ == "__main__":
    import sys
    if len(sys.argv) == 3 and sys.argv[1] == "backfill":
        backfill(Path(sys.argv[2]))
    print(json.dumps(summary(), indent=2, ensure_ascii=False, default=str))
