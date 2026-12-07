import unittest
import numpy as np
from carp_neural_memory import NeuralMemory

class TestMemory(unittest.TestCase):
    def test_gate_and_ranking(self):
        digest="a"*64
        m=NeuralMemory(digest,capacity=3)
        a,b=np.eye(256,dtype=np.float32)[:2]
        with self.assertRaises(ValueError):m.remember("A","1","ROI1",a,model_digest=digest)
        m.remember("A","1","ROI1",a,model_digest=digest,confirmed=True)
        m.remember("B","2","ROI1",b,model_digest=digest,confirmed=True)
        m.remember("C","3","ROI2",a,model_digest=digest,confirmed=True)
        result=m.search(a,"ROI1",model_digest=digest)
        self.assertEqual([x["identity"] for x in result["candidates"]],["A","B"])
        self.assertEqual(result["status"],"manual_review")
        self.assertFalse(result["calibrated_probability"])
        self.assertEqual(m.search(a,"ROI1",model_digest=digest,exclude_observation="1")["candidates"][0]["identity"],"B")
        with self.assertRaises(ValueError):m.search(a,"ROI1",model_digest="b"*64)
        with self.assertRaises(ValueError):m.remember("A","1","ROI1",a,model_digest=digest,confirmed=True)
    def test_invalid_vectors(self):
        m=NeuralMemory("a"*64)
        for vector in [np.zeros(256),np.ones(255),np.full(256,np.nan)]:
            with self.assertRaises(ValueError):m.search(vector,"ROI1",model_digest="a"*64)
if __name__=="__main__":unittest.main()
