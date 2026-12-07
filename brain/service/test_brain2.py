import unittest
from unittest.mock import patch
from supina_brain.brain2 import Brain2,MemoryRecord
class Brain2Tests(unittest.TestCase):
    def setUp(self):
        self.b=Brain2()
        self.r=MemoryRecord("fish1","photo1","carp","left",{"middle":object()})
    def test_confirm_required(self):
        with self.assertRaises(ValueError):self.b.remember(self.r)
    def test_duplicate(self):
        self.b.remember(self.r,confirmed=True)
        with self.assertRaises(ValueError):self.b.remember(self.r,confirmed=True)
    def test_scope_and_self(self):
        self.b.remember(self.r,confirmed=True)
        self.assertEqual(self.b.think({"middle":object()},"carp","right")["status"],"no_reference")
        self.assertEqual(self.b.think({"middle":object()},"carp","left",exclude_observation="photo1")["status"],"no_reference")
    @patch("supina_brain.brain2.compare_regions")
    def test_ambiguity(self,compare):
        compare.return_value={"best_region_score":50,"usable_regions":1,"regions":{"middle":50}}
        self.b.remember(self.r,confirmed=True)
        self.b.remember(MemoryRecord("fish2","photo2","carp","left",{"middle":object()}),confirmed=True)
        result=self.b.think({"middle":object()},"carp","left",policy={"min_score":20,"min_margin":5})
        self.assertEqual(result["status"],"ambiguous")
        self.assertEqual(len(self.b.records),2)
