import tempfile,unittest
from pathlib import Path
import numpy as np
from carp_neural_store import NeuralStore
from cognitive_core import CognitiveCore,Policy

class TestCore(unittest.TestCase):
    def test_decisions(self):
        with tempfile.TemporaryDirectory() as d:
            digest="a"*64
            store=NeuralStore(Path(d)/"memory.sqlite",digest)
            a,b,c=np.eye(256,dtype=np.float32)[:3]
            core=CognitiveCore(store,Policy(digest))
            self.assertEqual(core.assess("owner",[("ROI1",a)])["action"],"request_reference")
            for z in ("ROI1","ROI2"):
                for f,v in (("A",a),("B",b)):
                    store.remember("owner",f,z+f,z,v,confirmed=True)
            self.assertEqual(core.assess("owner",[("ROI1",a)])["action"],"request_other_region")
            match=core.assess("owner",[("ROI1",a),("ROI2",a)])
            self.assertEqual(match["proposed_identity"],"A")
            self.assertFalse(match["automatic_identity_write"])
            self.assertEqual(core.assess("owner",[("ROI1",a),("ROI2",b)])["reason"],"conflicting_regions")
            self.assertIsNone(core.assess("owner",[("ROI1",c),("ROI2",c)])["proposed_identity"])
            self.assertEqual(core.assess("other",[("ROI1",a)])["action"],"request_reference")
            with self.assertRaises(ValueError):CognitiveCore(store,Policy("b"*64))
            with self.assertRaises(ValueError):core.assess("owner",[("ROI1",a),("ROI1",a)])
if __name__=="__main__":unittest.main()
