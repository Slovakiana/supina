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

    def test_worker_lifecycle(self):
        from memory.training_worker import run_one
        from memory.training_queue import claim
        import sqlite3
        m={"ready":True,"manifest_sha256":"a"*64,"samples":[{"sha256":"b"*64}],"counts":{"train":{"identities":60,"photos":200},"validation":{"identities":20},"test":{"identities":50}}}
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/"q.db"
            self.assertTrue(enqueue(p,m,{"b"*64})[0])
            def trainer(digest):
                self.assertIsNone(claim(p))
                return {"status":"candidate_saved","manifest_sha256":digest}
            self.assertEqual(run_one(p,trainer)["status"],"completed")
            self.assertEqual(run_one(p,trainer)["status"],"idle")
            with sqlite3.connect(p) as db:
                self.assertEqual(db.execute("SELECT status FROM jobs").fetchone()[0],"completed")
    def test_worker_rejects_invalid_candidate(self):
        from memory.training_worker import run_one
        m={"ready":True,"manifest_sha256":"a"*64,"samples":[{"sha256":"b"*64}],"counts":{"train":{"identities":60,"photos":200},"validation":{"identities":20},"test":{"identities":50}}}
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/"q.db"
            self.assertTrue(enqueue(p,m,{"b"*64})[0])
            self.assertEqual(run_one(p,lambda digest:{"status":"candidate_saved","manifest_sha256":"wrong"})["status"],"failed")
