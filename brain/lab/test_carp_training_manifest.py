import hashlib,json,tempfile,unittest
from pathlib import Path
from PIL import Image
from carp_training_manifest import admit

class TestAdmission(unittest.TestCase):
    def test_valid_and_rejections(self):
        with tempfile.TemporaryDirectory() as d:
            root=Path(d);rows=[]
            for i in range(2):
                f=root/f"{i}.png";Image.new("RGB",(32,32),(i,0,0)).save(f)
                rows.append(dict(species="Cyprinus carpio",identity="fish",identity_verified=True,training_allowed=True,identity_verified_by="reviewer",verification_reference="tag-record",permission_reference="consent-record",capture_event=str(i),observation=str(i),file=f.name,sha256=hashlib.sha256(f.read_bytes()).hexdigest(),split="train",side="left"))
            p=root/"manifest.json"
            def run():
                p.write_text(json.dumps(rows));return admit(p,root)
            self.assertEqual(run()["eligible_identity_sides"],1)
            for key,value in [("split","test"),("training_allowed",False),("capture_event","0"),("sha256","bad"),("file","../outside.png")]:
                old=rows[1][key];rows[1][key]=value
                with self.assertRaises(ValueError):run()
                rows[1][key]=old
if __name__=="__main__":unittest.main()
