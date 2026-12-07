"""Offline tests for the neural signal and rank fusion. No network or real weights."""
import os
import unittest
from unittest.mock import patch

import numpy as np
from fastapi.testclient import TestClient

from service import app as svc
from service import neural as N
from supina_brain import features as F
from supina_brain.brain import Candidate as GeoCandidate, Decision


def unit(seed):
    v = np.random.default_rng(seed).normal(size=256).astype(np.float32)
    return v / np.linalg.norm(v)


class NeuralUnitTests(unittest.TestCase):
    def test_is_carp(self):
        self.assertTrue(N.is_carp("Kapor lysec"))
        self.assertTrue(N.is_carp("Sazan"))
        self.assertFalse(N.is_carp("Amur"))

    def test_similarity(self):
        a = {"ROI1": unit(1), "ROI2": unit(2)}
        self.assertAlmostEqual(N.similarity(a, a), 1.0, places=5)
        self.assertIsNone(N.similarity({"ROI1": unit(1)}, {"ROI2": unit(2)}))
        self.assertAlmostEqual(N.similarity(a, {"ROI1": a["ROI1"]}), 1.0, places=5)

    def test_rois(self):
        rng = np.random.default_rng(42)
        img = rng.integers(10, 240, (600, 1000, 3), dtype=np.uint8)
        full = np.full((600, 1000), 255, np.uint8)
        out = N.rois(img, full)
        self.assertEqual(sorted(out), ["ROI1", "ROI2"])
        self.assertEqual(out["ROI1"].shape, (128, 160))
        self.assertEqual(N.rois(img, np.zeros_like(full)), {})
        self.assertEqual(N.rois(img[:100, :150], full[:100, :150]), {})

    def test_missing_weights_disables(self):
        with patch.dict(N._state, {}, clear=True), patch.dict(os.environ, {"BRAIN_ENCODER": "Z:/none.safetensors"}):
            self.assertFalse(N.status()["enabled"])
            self.assertEqual(N.embed(np.zeros((10, 10, 3), np.uint8), np.zeros((10, 10), np.uint8)), {})


class FakeCut:
    image = np.zeros((10, 10, 3), np.uint8)
    mask = np.zeros((10, 10), np.uint8)
    uncertain = False


class FusionTests(unittest.TestCase):
    """identify() merges geometry and neural candidates without mixing scales."""

    def run_identify(self, geo, neural_sims):
        rows = [{"id": f"c{i}", "fish_id": fid, "photo_path": f"p{i}.jpg", "side": "left"}
                for i, fid in enumerate(neural_sims)]
        q = {"ROI1": unit(0)}

        def entry(row, token, neural):
            s = neural_sims[row["fish_id"]]
            # vector with cosine s to the query
            o = unit(99) - (unit(99) @ q["ROI1"]) * q["ROI1"]
            o /= np.linalg.norm(o)
            v = (s * q["ROI1"] + np.sqrt(1 - s * s) * o).astype(np.float32)
            feats = F.Features(np.zeros((20, 2), np.float32), np.zeros((20, 128), np.float32))
            return feats, {"ROI1": v}

        dec = Decision([GeoCandidate(fid, sc, f"c{list(neural_sims).index(fid)}", .5) for fid, sc in geo], not geo)
        feats = F.Features(np.zeros((20, 2), np.float32), np.zeros((20, 128), np.float32))
        with patch.object(svc, "_token", return_value="t"), \
             patch.object(svc, "_decode_photo", return_value=np.zeros((10, 10, 3), np.uint8)), \
             patch.object(svc, "_gallery", return_value=rows), \
             patch.object(svc, "_analyze", return_value=([feats], FakeCut())), \
             patch.object(svc, "_gallery_entry", side_effect=entry), \
             patch.object(N, "status", return_value={"enabled": True}), \
             patch.object(N, "embed", return_value=q), \
             patch.object(svc.Brain, "identify", return_value=dec):
            r = TestClient(svc.app).post(
                "/v2/identify",
                data={"water_id": "12345678-1234-1234-1234-123456789abc", "species": "Kapor lysec", "side": "left"},
                files={"photo": ("a.jpg", b"x", "image/jpeg")}, headers={"Authorization": "Bearer t"})
        self.assertEqual(r.status_code, 200, r.text)
        return r.json()

    def test_neural_only_candidate_added(self):
        body = self.run_identify([], {"A": .9, "B": .2})
        self.assertEqual(body["status"], "manual_review")
        self.assertEqual([c["fish_id"] for c in body["candidates"]], ["A"])
        self.assertEqual(body["candidates"][0]["geometric_score"], 0)
        self.assertAlmostEqual(body["candidates"][0]["neural_similarity"], .9, places=3)
        self.assertIn("carp-neural", body["model"])

    def test_agreement_ranks_first(self):
        body = self.run_identify([("A", 30), ("B", 40)], {"A": .8, "B": .1, "C": .7})
        ids = [c["fish_id"] for c in body["candidates"]]
        self.assertEqual(ids[0], "A")  # both signals rank A high
        self.assertEqual(set(ids), {"A", "B", "C"})
        self.assertFalse(body["automatic_identity_write"])

    def test_weak_neural_alone_insufficient(self):
        body = self.run_identify([], {"A": .3})
        self.assertEqual(body["status"], "insufficient_evidence")


if __name__ == "__main__":
    unittest.main()
