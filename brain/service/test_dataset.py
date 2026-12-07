"""Offline tests for the local training dataset collector."""
import io
import os
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

import numpy as np
from PIL import Image

from service import app as svc
from service import dataset as D


def jpeg():
    b = io.BytesIO(); Image.new("RGB", (32, 32), (90, 120, 30)).save(b, format="JPEG")
    return b.getvalue()


def row(**kw):
    r = {"id": "c1", "fish_id": "F1", "photo_path": "u/a.jpg", "side": "left", "visibility": "public",
         "fish": {"water_id": "W1", "species": "Kapor lysec"}}
    r.update(kw)
    return r


CUT = SimpleNamespace(image=np.full((40, 60, 3), 120, np.uint8), mask=np.full((40, 60), 255, np.uint8))


class DatasetTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.env = patch.dict(os.environ, {"BRAIN_DATASET_DIR": self.tmp.name})
        self.env.start()

    def tearDown(self):
        self.env.stop()
        self.tmp.cleanup()

    def test_disabled_without_dir(self):
        with patch.dict(os.environ, {}, clear=True):
            self.assertFalse(D.enabled())
            D.record(row(), jpeg(), CUT)  # no-op, no crash
            self.assertEqual(D.summary(), {"enabled": False})

    def test_record_usable_and_files(self):
        D.record(row(), jpeg(), CUT, points=120, rois=["ROI1"])
        s = D.summary()
        self.assertEqual((s["usable"], s["fish"], s["recaptured_fish_same_side"]), (1, 1, 0))
        self.assertTrue((Path(self.tmp.name) / "flanks" / "c1.png").exists())
        self.assertEqual(len(list((Path(self.tmp.name) / "photos").glob("*.jpg"))), 1)
        self.assertTrue(D.known(row()))
        self.assertFalse(D.known(row(fish_id="F2")))  # relabel must be re-recorded

    def test_recapture_counts_same_side_only(self):
        D.record(row(id="c1"), jpeg(), CUT)
        D.record(row(id="c2", photo_path="u/b.jpg"), jpeg(), CUT)
        D.record(row(id="c3", photo_path="u/c.jpg", side="right"), jpeg(), CUT)
        self.assertEqual(D.summary()["recaptured_fish_same_side"], 1)

    def test_private_and_unlabeled_not_collected(self):
        D.record(row(visibility="private"), jpeg(), CUT)
        D.record(row(id="c2", fish_id=None), jpeg(), CUT)
        self.assertEqual(D.summary()["observations"], 0)

    def test_unusable_excluded_from_training_counts(self):
        D.record(row(), jpeg(), unusable_reason="no fish")
        s = D.summary()
        self.assertEqual((s["observations"], s["usable"], s["unusable"], s["fish"]), (1, 0, 1, 0))

    def test_relabel_event(self):
        D.record(row(), jpeg(), CUT)
        D.record(row(fish_id="F2"), jpeg(), CUT)
        events = [e["event"] for e in D.summary()["last_events"]]
        self.assertIn("relabeled", events)

    def test_forget_removes_files(self):
        D.record(row(), jpeg(), CUT)
        D.forget("c1")
        self.assertEqual(D.summary()["observations"], 0)
        self.assertFalse(list(Path(self.tmp.name).rglob("*.jpg")))
        self.assertFalse(list(Path(self.tmp.name).rglob("c1*.png")))

    def test_service_forgets_deleted_catch(self):
        D.record(row(), jpeg(), CUT)

        class Gone:
            status_code = 404
            def __enter__(self): return self
            def __exit__(self, *a): return False
        with tempfile.TemporaryDirectory() as cache, patch.object(svc, "CACHE", Path(cache)), \
             patch.object(svc.httpx, "stream", lambda *a, **k: Gone()):
            self.assertEqual(svc._gallery_entry_status(row(), "t", False)[2], svc.UNAVAILABLE)
        self.assertEqual(D.summary()["observations"], 0)

    def test_service_forgets_catch_made_private(self):
        D.record(row(), jpeg(), CUT)
        with tempfile.TemporaryDirectory() as cache, patch.object(svc, "CACHE", Path(cache)), \
             patch.object(svc.httpx, "stream", side_effect=svc.httpx.ConnectError("offline")):
            svc._gallery_entry_status(row(visibility="private"), "t", False)
        self.assertEqual(D.summary()["observations"], 0)


if __name__ == "__main__":
    unittest.main()
