"""Pamäť mozgu: SQLite v dátovom priečinku majiteľa.

Priečinok (predvolene ~/SupinaMozog, alebo SUPINA_HOME):
  inbox/      sem sa dávajú fotky úlovkov (podpriečinky sú v poriadku)
  vyrezy/     zarovnané výrezy rýb (len ryba, pozadie čierne) a masky
  modely/     váhy neurónových sietí (.safetensors) a ich správy
  zaklad/     predspracované verejné fotky kaprov (Zenodo) na pripomínanie
  mozog.sqlite
"""

from __future__ import annotations

import io
import json
import os
import sqlite3
from contextlib import contextmanager
from datetime import datetime, timezone
from pathlib import Path

import numpy as np

SCHEMA = """
CREATE TABLE IF NOT EXISTS catches(
  id INTEGER PRIMARY KEY,
  sha TEXT UNIQUE NOT NULL,          -- SHA-256 pôvodnej fotky (duplicita = to isté)
  source TEXT NOT NULL,              -- cesta k pôvodnej fotke (ostáva u majiteľa)
  added TEXT NOT NULL,
  taken TEXT,                        -- čas z EXIF, ak je
  status TEXT NOT NULL,              -- ok | rejected
  reason TEXT,                       -- prečo bol odmietnutý
  side TEXT,                         -- left | right (viditeľný bok)
  uncertain INTEGER NOT NULL DEFAULT 0,  -- smer hlavy nie je istý
  quality TEXT,                      -- JSON ukazovatele kvality
  points INTEGER NOT NULL DEFAULT 0, -- počet bodov odtlačku šupín
  crop TEXT,                         -- súbor výrezu (relatívne k vyrezy/)
  fish INTEGER                       -- skupina „tá istá ryba“ (z potvrdení)
);
CREATE TABLE IF NOT EXISTS prints(
  catch INTEGER NOT NULL REFERENCES catches(id) ON DELETE CASCADE,
  variant INTEGER NOT NULL,          -- 0 = ako na fotke, 1 = zrkadlo (pri neistote)
  data BLOB NOT NULL,
  PRIMARY KEY(catch, variant)
);
CREATE TABLE IF NOT EXISTS deep_prints(
  catch INTEGER NOT NULL REFERENCES catches(id) ON DELETE CASCADE,
  variant INTEGER NOT NULL,          -- druhé oči (ALIKED): body a popisy na rybe
  data BLOB NOT NULL,
  PRIMARY KEY(catch, variant)
);
CREATE TABLE IF NOT EXISTS embeddings(
  catch INTEGER NOT NULL REFERENCES catches(id) ON DELETE CASCADE,
  model TEXT NOT NULL,               -- SHA-256 váh; verzie sa nikdy nemiešajú
  variant INTEGER NOT NULL,
  vec BLOB NOT NULL,                 -- (dlaždice × 256) float32
  PRIMARY KEY(catch, model, variant)
);
CREATE TABLE IF NOT EXISTS pairs(
  a INTEGER NOT NULL, b INTEGER NOT NULL,   -- a < b
  geo INTEGER,                       -- zhodné body šupín po geometrickom overení
  sim REAL,                          -- podobnosť neurónových odtlačkov (-1..1)
  deep INTEGER,                      -- zhodné body druhých očí po našom overení
  model TEXT,                        -- ktorým modelom sa počítalo sim
  level TEXT NOT NULL DEFAULT 'nic', -- silna | mozna | nic
  verdict TEXT,                      -- same | different | unsure (rozhodol človek)
  decided TEXT,
  computed TEXT,
  PRIMARY KEY(a, b)
);
CREATE INDEX IF NOT EXISTS pairs_level ON pairs(level, verdict);
CREATE TABLE IF NOT EXISTS fish(
  id INTEGER PRIMARY KEY,
  name TEXT,
  created TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS models(
  sha TEXT PRIMARY KEY,
  file TEXT NOT NULL,
  kind TEXT NOT NULL,                -- zaklad | ucenie
  parent TEXT,
  created TEXT NOT NULL,
  status TEXT NOT NULL,              -- active | candidate | retired | rejected
  report TEXT NOT NULL DEFAULT '{}'
);
CREATE TABLE IF NOT EXISTS journal(
  id INTEGER PRIMARY KEY,
  ts TEXT NOT NULL,
  kind TEXT NOT NULL,
  detail TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS state(key TEXT PRIMARY KEY, value TEXT NOT NULL);
"""


def now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def default_root() -> Path:
    return Path(os.environ.get("SUPINA_HOME", Path.home() / "SupinaMozog"))


class Home:
    """Dátový priečinok a databáza mozgu."""

    def __init__(self, root: str | Path | None = None):
        self.root = Path(root) if root else default_root()
        self.inbox = self.root / "inbox"
        self.crops = self.root / "vyrezy"
        self.models = self.root / "modely"
        self.base = self.root / "zaklad"
        for d in (self.inbox, self.crops, self.models, self.base):
            d.mkdir(parents=True, exist_ok=True)
        self.path = self.root / "mozog.sqlite"
        with self.db() as c:
            c.executescript(SCHEMA)
            cols = {r[1] for r in c.execute("PRAGMA table_info(pairs)")}
            if "deep" not in cols:  # staršia pamäť: doplniť stĺpec, nič nemazať
                c.execute("ALTER TABLE pairs ADD COLUMN deep INTEGER")

    @contextmanager
    def db(self):
        c = sqlite3.connect(self.path, timeout=30)
        c.row_factory = sqlite3.Row
        c.execute("PRAGMA foreign_keys=ON")
        c.execute("PRAGMA journal_mode=WAL")
        try:
            yield c
            c.commit()
        except BaseException:
            c.rollback()
            raise
        finally:
            c.close()

    # ---------- denník ----------
    def log(self, kind: str, **detail) -> None:
        with self.db() as c:
            c.execute("INSERT INTO journal(ts,kind,detail) VALUES(?,?,?)",
                      (now(), kind, json.dumps(detail, ensure_ascii=False)))

    def journal(self, limit: int = 200) -> list[dict]:
        with self.db() as c:
            rows = c.execute("SELECT * FROM journal ORDER BY id DESC LIMIT ?",
                             (limit,)).fetchall()
        return [dict(r, detail=json.loads(r["detail"])) for r in rows]

    # ---------- stav ----------
    def get(self, key: str, default=None):
        with self.db() as c:
            r = c.execute("SELECT value FROM state WHERE key=?", (key,)).fetchone()
        return json.loads(r["value"]) if r else default

    def put(self, key: str, value) -> None:
        with self.db() as c:
            c.execute("INSERT INTO state(key,value) VALUES(?,?) ON CONFLICT(key) "
                      "DO UPDATE SET value=excluded.value", (key, json.dumps(value)))

    # ---------- čo mozog práve robí (pre panel „Mozog naživo“) ----------
    def activity(self, stage: str, text: str, done: int = 0, total: int = 0, **extra) -> None:
        self.put("activity", {"stage": stage, "text": text, "done": done, "total": total,
                              "ts": now(), **extra})

    def idle(self) -> None:
        self.activity("idle", "Odpočívam a čakám na nové fotky.")

    # ---------- modely ----------
    def active_model(self) -> dict | None:
        with self.db() as c:
            r = c.execute("SELECT * FROM models WHERE status='active'").fetchone()
        return dict(r) if r else None

    def model(self, sha: str) -> dict | None:
        with self.db() as c:
            r = c.execute("SELECT * FROM models WHERE sha=?", (sha,)).fetchone()
        return dict(r) if r else None

    def model_list(self) -> list[dict]:
        with self.db() as c:
            rows = c.execute("SELECT * FROM models ORDER BY created DESC").fetchall()
        return [dict(r, report=json.loads(r["report"])) for r in rows]

    # ---------- úlovky ----------
    def catches(self, status: str | None = "ok") -> list[dict]:
        with self.db() as c:
            if status:
                rows = c.execute("SELECT * FROM catches WHERE status=? ORDER BY id",
                                 (status,)).fetchall()
            else:
                rows = c.execute("SELECT * FROM catches ORDER BY id").fetchall()
        return [dict(r) for r in rows]

    def catch(self, cid: int) -> dict | None:
        with self.db() as c:
            r = c.execute("SELECT * FROM catches WHERE id=?", (cid,)).fetchone()
        return dict(r) if r else None


# ---------- polia do BLOB ----------
def pack(**arrays) -> bytes:
    buf = io.BytesIO()
    np.savez(buf, **arrays)
    return buf.getvalue()


def unpack(blob: bytes) -> dict[str, np.ndarray]:
    with np.load(io.BytesIO(blob), allow_pickle=False) as z:
        return {k: z[k] for k in z.files}


def vec_bytes(v: np.ndarray) -> bytes:
    v = np.asarray(v, "<f4")
    return np.array(v.shape, "<i4").tobytes() + v.tobytes()


def vec_from(blob: bytes) -> np.ndarray:
    n = np.frombuffer(blob[:8], "<i4")
    return np.frombuffer(blob[8:], "<f4").reshape(n)
