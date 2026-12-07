import tempfile
import unittest
from pathlib import Path
import numpy as np
from carp_neural_store import NeuralStore

class TestStore(unittest.TestCase):
    def test_persistence_and_isolation(self):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/"memory.sqlite"
            a=np.eye(256,dtype=np.float32)[0]
            s=NeuralStore(p,"a"*64,capacity=1)
            with self.assertRaises(ValueError):s.remember("owner","fish","photo","ROI1",a)
            s.remember("owner","fish","photo","ROI1",a,confirmed=True)
            s=NeuralStore(p,"a"*64,capacity=1)
            self.assertEqual(s.search("owner",a,"ROI1")["candidates"][0]["identity"],"fish")
            self.assertEqual(s.search("other",a,"ROI1")["candidates"],[])
            self.assertEqual(NeuralStore(p,"b"*64).search("owner",a,"ROI1")["candidates"],[])
            with self.assertRaises(ValueError):s.remember("owner","fish","new","ROI1",a,confirmed=True)
if __name__=="__main__":unittest.main()
