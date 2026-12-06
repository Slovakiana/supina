import hashlib
import unittest
from memory.build_manifest import build

def row(i,fish="a",owner="owner",**extra):
    return dict(owner_id=owner,identity_id=fish,id=str(i),sha256=hashlib.sha256(str(i).encode()).hexdigest(),storage_key="private/"+str(i),species="carp",anatomical_side="left",status="confirmed",training_consent=True,**{}) | extra

class ManifestTests(unittest.TestCase):
    def test_consent(self):
        d=build([row(1),row(2),row(3,training_consent=False),row(4,status="pending")])
        self.assertEqual(len(d["samples"]),2)
        self.assertEqual(d["excluded"]["unconfirmed_or_no_consent"],2)
    def test_duplicates(self):
        d=build([row(1),row(1),row(2)])
        self.assertEqual(len(d["samples"]),2)
    def test_conflict(self):
        d=build([row(1),row(1,fish="b"),row(2)])
        self.assertEqual(d["samples"],[])
        self.assertEqual(d["excluded"]["conflicting_identity"],1)
    def test_same_split(self):
        d=build([row(i,fish=str(i//4),anatomical_side="left" if i%4<2 else "right") for i in range(120)])
        for s in d["samples"]:
            self.assertEqual(len({r["split"] for r in d["samples"] if r["identity_id"]==s["identity_id"]}),1)
    def test_reproducibility(self):
        rows=[row(i,fish=str(i//2)) for i in range(80)]
        self.assertEqual(build(rows)["manifest_sha256"],build(rows[::-1])["manifest_sha256"])
    def test_empty(self):
        self.assertFalse(build([])["ready"])
if __name__=="__main__":unittest.main()
