import hashlib,json,sqlite3,tempfile,unittest
from pathlib import Path
from brain_cycle import Cycle

class TestBrain:
    digest="a"*64
    def __init__(self,path):self.path=path;self.events=[]
    def connect(self):return sqlite3.connect(self.path)
    def log(self,kind,detail,db=None):self.events.append((kind,detail))

class CycleTest(unittest.TestCase):
    def test_audit_and_idempotence(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp);brain=TestBrain(root/"db.sqlite")
            calls=[]
            def train(weights,manifest,images,out,ref,on_epoch):
                calls.append(ref);on_epoch({"epoch":1,"loss":.5})
                return dict(status="retained_parent",manifest_sha256=hashlib.sha256(manifest.read_bytes()).hexdigest(),parent_digest=brain.digest,automatic_activation=False)
            cycle=Cycle(brain,root/"weights",root/"inbox",root/"out",trainer=train)
            folder=root/"inbox"/"bundle";folder.mkdir();(folder/"images").mkdir()
            m=folder/"manifest.json";m.write_text("[]")
            self.assertEqual(cycle.tick()["decision"],"idle_or_no_new_audited_bundle")
            (folder/"audit.json").write_text(json.dumps(dict(approved=True,manifest_sha256=hashlib.sha256(m.read_bytes()).hexdigest(),review_reference="unit-test")))
            self.assertEqual(cycle.tick()["decision"],"retained_parent")
            self.assertEqual(cycle.tick()["decision"],"idle_or_no_new_audited_bundle")
            self.assertEqual(len(calls),1)
            self.assertEqual([x[0] for x in brain.events],["LEARNING_START","LEARNING_EPOCH","LEARNING_END"])
if __name__=="__main__":unittest.main()
