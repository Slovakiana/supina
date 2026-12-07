import unittest
import numpy as np,cv2
from supina_brain.quality import assess
class QualityTests(unittest.TestCase):
    def test_blank(self):
        r=assess(np.zeros((100,200),np.uint8))
        self.assertEqual(r["status"],"insufficient_features")
        self.assertEqual(r["dark_fraction"],1.)
    def test_blur(self):
        a=np.random.default_rng(42).integers(0,256,(150,300),dtype=np.uint8)
        self.assertGreater(assess(a)["focus_indicator"],assess(cv2.GaussianBlur(a,(9,9),2))["focus_indicator"])
    def test_empty_mask(self):
        a=np.zeros((100,200),np.uint8)
        with self.assertRaises(ValueError):assess(a,a)
