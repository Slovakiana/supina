"""Offline contract tests. No production requests or model downloads."""
import os
import tempfile
import unittest
from unittest.mock import patch, MagicMock
from pathlib import Path
import httpx
from fastapi.testclient import TestClient
from service import app as svc

class ContractTests(unittest.TestCase):
    def setUp(self):
        self.client=TestClient(svc.app)

    def test_health(self):
        self.assertEqual(self.client.get("/health").status_code,200)
        self.assertTrue(self.client.get("/health").json()["ok"])

    def test_enroll_requires_auth(self):
        self.assertEqual(self.client.post("/enroll",json={"catch_id":"test"}).status_code,401)

    def test_identify_requires_auth(self):
        response=self.client.post("/identify",data={"water_id":"test","species":"carp","side":"left"},files={"photo":("test.jpg",b"invalid","image/jpeg")})
        self.assertEqual(response.status_code,401)

    @patch.object(svc.httpx,"get",side_effect=httpx.ConnectError("offline"))
    def test_auth_unavailable(self,mock):
        self.assertEqual(self.client.post("/enroll",json={"catch_id":"test"},headers={"Authorization":"Bearer test"}).status_code,503)

    @patch.object(svc,"_token",return_value="test")
    def test_invalid_image(self,mock):
        response=self.client.post("/identify",data={"water_id":"test","species":"carp","side":"left"},files={"photo":("test.jpg",b"invalid","image/jpeg")},headers={"Authorization":"Bearer test"})
        self.assertEqual(response.status_code,400)

    def test_cache_key(self):
        a=svc._cache_file("../escape","photo/a","left")
        b=svc._cache_file("../escape","photo/b","left")
        self.assertEqual(a.parent,svc.CACHE)
        self.assertNotEqual(a,b)
        self.assertNotEqual(a,svc._cache_file("../escape","photo/a","right"))

if __name__=="__main__":
    unittest.main()
