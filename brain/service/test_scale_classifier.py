import unittest
from pathlib import Path
import tempfile
import numpy as np
from lab.train_scale_classifier import train,patch_features
class ScaleClassifierTests(unittest.TestCase):
    def test_patch(self):
        a=patch_features(np.full((100,100),128,np.uint8),[50,50,16,12,0,.1])
        self.assertEqual(a.shape,(1024,))
        self.assertTrue(np.allclose(a,128/255))
    def test_invalid(self):
        with self.assertRaises(ValueError):patch_features(np.zeros((100,100),np.uint8),[200,50,16,12,0,.1])
    def test_no_labels(self):
        with tempfile.TemporaryDirectory() as d:
            root=Path(d)
            result=train({"images":[]},[],root,root/"out")
            self.assertEqual(result["status"],"insufficient_reviewed_data")
            self.assertFalse((root/"out").exists())
