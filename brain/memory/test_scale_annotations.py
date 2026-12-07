import unittest
from memory.scale_annotations import build,template
class ScaleAnnotationsTests(unittest.TestCase):
    def setUp(self):
        self.report={"images":[{"image_id":"a","ellipses":[[1,2,3,4,0,.1],[2,3,4,5,0,.2]]}]}
    def test_unreviewed(self):
        self.assertEqual(build(self.report,template(self.report))["usable"],0)
    def test_review(self):
        rows=template(self.report);rows[0]["label"]="scale";rows[1]["label"]="not_scale"
        r=build(self.report,rows)
        self.assertEqual((r["positive"],r["negative"]),(1,1))
        self.assertFalse(r["ready"])
    def test_duplicates(self):
        row=template(self.report)[0]
        with self.assertRaises(ValueError):build(self.report,[row,row])
    def test_unknown(self):
        with self.assertRaises(ValueError):build(self.report,[{"image_id":"a","proposal_index":99,"label":"scale"}])
