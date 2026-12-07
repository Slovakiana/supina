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

    def test_full_local(self):
        from supina_brain.multiregion import encode_full_local,combined_evidence
        image=np.random.default_rng(42).integers(0,256,(180,400),dtype=np.uint8)
        f=encode_full_local(image)
        self.assertIn("full",f)
        self.assertIsNone(combined_evidence(f,{}))
        result=combined_evidence(f,f)
        self.assertGreater(result["full"],20)
        self.assertEqual(result["status"],"manual_review")
