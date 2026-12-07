import tempfile,unittest
from pathlib import Path
import numpy as np
from supina_brain.features import Features
from supina_brain.brain2 import Brain2,MemoryRecord
from supina_brain.persistent_memory import PersistentMemory
class PersistentMemoryTests(unittest.TestCase):
    def test_roundtrip(self):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/"memory.db"
            f=Features(np.zeros((8,2),np.float32),np.ones((8,128),np.float32))
            record=MemoryRecord("fish","obs","carp","left",{"middle":f})
            m=PersistentMemory(p)
            with self.assertRaises(ValueError):m.add("a",record)
            m.add("a",record,confirmed=True)
            m=PersistentMemory(p)
            self.assertEqual(m.load("b","carp","left"),[])
            self.assertEqual(m.load("a","carp","right"),[])
            rows=m.load("a","carp","left")
            self.assertEqual(rows[0].identity,"fish")
            np.testing.assert_array_equal(rows[0].regions["middle"].des,f.des)
            b=Brain2()
            for r in rows:b.remember(r,confirmed=True)
            self.assertEqual(len(b.records),1)
