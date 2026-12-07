import unittest
import numpy as np
from supina_brain.multiregion import encode_regions,compare_regions
class RegionTests(unittest.TestCase):
    def test_blank(self):
        self.assertEqual(encode_regions(np.zeros((180,400),np.uint8)),{})
    def test_empty(self):
        self.assertEqual(compare_regions({},{} )["best_region_score"],0)
    def test_same_texture(self):
        image=np.random.default_rng(42).integers(0,256,(180,400),dtype=np.uint8)
        f=encode_regions(image)
        self.assertGreaterEqual(len(f),2)
        self.assertGreater(compare_regions(f,f)["best_region_score"],20)
        self.assertEqual(compare_regions(f,f)["status"],"manual_review")
