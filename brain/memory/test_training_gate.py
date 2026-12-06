import unittest
from datetime import datetime,timezone
from memory.training_gate import decide
class TrainingGateTests(unittest.TestCase):
    def setUp(self):
        self.m={"ready":True,"manifest_sha256":"a"*64,"counts":{"train":{"identities":60,"photos":200},"validation":{"identities":25},"test":{"identities":50}}}
    def test_allowed(self):self.assertTrue(decide(self.m,{})[0])
    def test_unchanged(self):self.assertFalse(decide(self.m,{"manifest_sha256":"a"*64})[0])
    def test_active(self):self.assertFalse(decide(self.m,{"status":"running"})[0])
    def test_daily(self):self.assertFalse(decide(self.m,{"created_at":datetime.now(timezone.utc).isoformat()})[0])
    def test_too_few_new(self):self.assertFalse(decide(self.m,{"train_photos":150})[0])
    def test_held_out(self):
        self.m["counts"]["test"]["identities"]=6
        self.assertFalse(decide(self.m,{})[0])
