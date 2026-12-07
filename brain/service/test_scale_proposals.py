import unittest
import cv2
import numpy as np
from supina_brain.scale_proposals import propose
class ScaleProposalTests(unittest.TestCase):
    def test_blank(self):
        self.assertEqual(propose(np.zeros((180,320),np.uint8))["proposals"],[])
    def test_ellipses(self):
        image=np.zeros((180,320),np.uint8)
        for x in (45,100,155,210,265):
            for y in (45,90,135):cv2.ellipse(image,(x,y),(13,9),0,0,360,220,2)
        r=propose(image)
        self.assertGreaterEqual(len(r["proposals"]),10)
        self.assertLessEqual(len(r["proposals"]),20)
        self.assertEqual(r["status"],"unvalidated_scale_candidates")
    def test_mask(self):
        image=np.zeros((180,320),np.uint8)
        cv2.ellipse(image,(100,90),(13,9),0,0,360,220,2)
        self.assertEqual(propose(image,np.zeros_like(image))["proposals"],[])
    def test_invalid(self):
        with self.assertRaises(ValueError):propose(np.zeros((20,20),np.uint8))
