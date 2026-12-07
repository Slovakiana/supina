"""Bounded local training queue; staging only, no automatic model activation.
Inputs must be trusted private manifests and verified image inventories.
"""
import json,sqlite3
from pathlib import Path
from datetime import datetime,timezone
from memory.training_gate import decide
def enqueue(db_path,manifest,inventory):
    # Inventory must prove actual image bytes are available; metadata alone insufficient.
    samples=manifest.get("samples",[])
    if not samples or any(r["sha256"] not in inventory for r in samples):
        return False,"image_inventory_incomplete"
    now=datetime.now(timezone.utc)
    with sqlite3.connect(db_path,timeout=10) as db:
        db.execute("CREATE TABLE IF NOT EXISTS jobs (digest TEXT PRIMARY KEY, created_at TEXT NOT NULL, status TEXT NOT NULL, train_photos INTEGER NOT NULL)")
        db.execute("BEGIN IMMEDIATE")
        row=db.execute("SELECT digest,created_at,status,train_photos FROM jobs ORDER BY created_at DESC LIMIT 1").fetchone()
        prev=dict(zip(("manifest_sha256","created_at","status","train_photos"),row)) if row else {}
        if db.execute("SELECT 1 FROM jobs WHERE status IN ('queued','running') LIMIT 1").fetchone():return False,"job_already_active"
        if db.execute("SELECT 1 FROM jobs WHERE digest=?",(manifest.get("manifest_sha256"),)).fetchone():return False,"unchanged_manifest"
        ok,reason=decide(manifest,prev,now)
        if ok:db.execute("INSERT INTO jobs VALUES(?,?,?,?)",(manifest["manifest_sha256"],now.isoformat(),"queued",manifest["counts"]["train"]["photos"]))
        return ok,reason


def claim(db_path):
    with sqlite3.connect(db_path,timeout=10) as db:
        db.execute("BEGIN IMMEDIATE")
        if db.execute("SELECT 1 FROM jobs WHERE status='running' LIMIT 1").fetchone():return None
        row=db.execute("SELECT digest FROM jobs WHERE status='queued' ORDER BY created_at LIMIT 1").fetchone()
        if row is None:return None
        db.execute("UPDATE jobs SET status='running' WHERE digest=? AND status='queued'",row)
        return row[0]

def finish(db_path,digest,success):
    with sqlite3.connect(db_path,timeout=10) as db:
        cur=db.execute("UPDATE jobs SET status=? WHERE digest=? AND status='running'",("completed" if success else "failed",digest))
        if cur.rowcount!=1:raise ValueError("Job not running")
