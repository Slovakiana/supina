import unittest,tempfile
from pathlib import Path
from memory.training_queue import enqueue
class QueueTests(unittest.TestCase):
    def test_metadata_only_rejected(self):
        with tempfile.TemporaryDirectory() as d:
            self.assertEqual(enqueue(Path(d)/"q.db",{},set()),(False,"image_inventory_incomplete"))
    def test_one_job(self):
        m={"ready":True,"manifest_sha256":"a"*64,"samples":[{"sha256":"b"*64}],"counts":{"train":{"identities":60,"photos":200},"validation":{"identities":20},"test":{"identities":50}}}
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/"q.db"
            self.assertTrue(enqueue(p,m,{"b"*64})[0])
            self.assertFalse(enqueue(p,m,{"b"*64})[0])
