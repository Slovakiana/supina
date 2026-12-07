import unittest
import numpy as np
from supina_brain.features import Features
from supina_brain.landmark_graph import graph_evidence
class LandmarkGraphTests(unittest.TestCase):
    def test_similarity(self):
        rng=np.random.default_rng(42)
        xy=rng.uniform(0,500,(40,2)).astype(np.float32)
        des=rng.random((40,128),dtype=np.float32)
        a=Features(xy,des);b=Features(xy*1.3+30,des.copy())
        result=graph_evidence(a,b)
        self.assertEqual(result["support"],40)
        self.assertGreater(result["score"],30)
    def test_unrelated(self):
        rng=np.random.default_rng(42)
        a=Features(rng.random((40,2),dtype=np.float32)*500,rng.random((40,128),dtype=np.float32))
        b=Features(a.xy.copy(),rng.random((40,128),dtype=np.float32))
        self.assertEqual(graph_evidence(a,b)["score"],0)
    def test_empty(self):
        a=Features(np.zeros((0,2),np.float32),np.zeros((0,128),np.float32))
        self.assertEqual(graph_evidence(a,a)["score"],0)
