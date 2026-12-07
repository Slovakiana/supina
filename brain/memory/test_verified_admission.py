import unittest,tempfile,hashlib,json
from pathlib import Path
from memory.verified_admission import verified_enqueue
class VerifiedAdmissionTests(unittest.TestCase):
    def manifest(self,key,h):
        samples=[{"storage_key":key,"sha256":h}]
        return {"samples":samples,"manifest_sha256":hashlib.sha256(json.dumps(samples,sort_keys=True,separators=(",",":")).encode()).hexdigest()}
    def test_digest(self):
        with tempfile.TemporaryDirectory() as d:
            self.assertEqual(verified_enqueue(Path(d)/"q.db",{},d),(False,"manifest_digest_mismatch"))
    def test_changed_bytes(self):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d);(p/"a.jpg").write_bytes(b"changed")
            self.assertEqual(verified_enqueue(p/"q.db",self.manifest("a.jpg","0"*64),p),(False,"image_hash_mismatch"))
    def test_escape(self):
        with tempfile.TemporaryDirectory() as d:
            self.assertEqual(verified_enqueue(Path(d)/"q.db",self.manifest("../a.jpg","0"*64),d),(False,"missing_or_unsafe_image"))
