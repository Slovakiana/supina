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

class V2Tests(unittest.TestCase):
    def setUp(self):
        self.client=TestClient(svc.app)
        self.data={"water_id":"12345678-1234-1234-1234-123456789abc","species":"carp","side":"left"}
    def test_capabilities(self):
        r=self.client.get("/v2/capabilities").json()
        self.assertEqual(r["api_version"],2)
        self.assertFalse(r["automatic_identity_write"])
        self.assertTrue(r["identification_enabled"])
    def test_capabilities_kill_switch(self):
        with patch.dict(os.environ,{"BRAIN_IDENTIFY_ENABLED":"0"}):
            self.assertFalse(self.client.get("/v2/capabilities").json()["identification_enabled"])
    def test_gallery_uses_public_photo_url(self):
        seen=[]
        class R:
            status_code=404
            def __enter__(self):return self
            def __exit__(self,*a):return False
        def fake(method,url,**kw):
            seen.append(url);return R()
        with patch.object(svc.httpx,"stream",fake):
            self.assertIsNone(svc._prints_for({"id":"c","photo_path":"u/a b.jpg","side":"left"},"t"))
        self.assertIn("/storage/v1/object/public/catch-photos/u/a%20b.jpg",seen[0])
    def test_auth(self):
        r=self.client.post("/v2/identify",data=self.data,files={"photo":("a.jpg",b"bad","image/jpeg")})
        self.assertEqual(r.status_code,401)
    @patch.object(svc,"identify")
    def test_manual_review(self,identify):
        identify.return_value=svc.IdentifyResult(is_new=False,candidates=[svc.Candidate(fish_id="a",catch_id="b",score=40,confidence=.99)],model="test",gallery=1,took_ms=12)
        r=self.client.post("/v2/identify",data=self.data,files={"photo":("a.jpg",b"test","image/jpeg")}).json()
        self.assertEqual(r["status"],"manual_review")
        self.assertEqual(r["candidates"][0]["geometric_score"],40)
        self.assertNotIn("confidence",r["candidates"][0])
        self.assertFalse(r["automatic_identity_write"])
    @patch.object(svc,"identify")
    def test_empty_gallery(self,identify):
        identify.return_value=svc.IdentifyResult(is_new=True,candidates=[],model="test",gallery=0,took_ms=12)
        r=self.client.post("/v2/identify",data=self.data,files={"photo":("a.jpg",b"test","image/jpeg")}).json()
        self.assertEqual(r["status"],"insufficient_evidence")

    @patch.object(svc.httpx,"get")
    def test_gallery_overflow(self,get):
        get.return_value.status_code=200
        get.return_value.json.return_value=[{}]*(svc.MAX_GALLERY+1)
        with self.assertRaises(svc.HTTPException) as ctx:
            svc._gallery("token","water","carp","left")
        self.assertEqual(ctx.exception.status_code,503)

    def test_decode_valid(self):
        import io
        from PIL import Image
        f=io.BytesIO();Image.new("RGB",(32,32)).save(f,format="JPEG")
        self.assertEqual(svc._decode_photo(f.getvalue()).shape,(32,32,3))
    def test_decode_large_header(self):
        import io,struct,zlib
        def chunk(name,data):return struct.pack(">I",len(data))+name+data+struct.pack(">I",zlib.crc32(name+data)&0xffffffff)
        png=b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">IIBBBBB",6000,6000,8,2,0,0,0))+chunk(b"IDAT",zlib.compress(b""))+chunk(b"IEND",b"")
        with self.assertRaises(svc.HTTPException) as ctx:svc._decode_photo(png)
        self.assertEqual(ctx.exception.status_code,413)
    def test_decode_unsupported(self):
        import io
        from PIL import Image
        f=io.BytesIO();Image.new("RGB",(32,32)).save(f,format="GIF")
        with self.assertRaises(svc.HTTPException) as ctx:svc._decode_photo(f.getvalue())
        self.assertEqual(ctx.exception.status_code,400)

    def test_readiness_unloaded(self):
        from supina_brain import segment
        with tempfile.TemporaryDirectory() as d,patch.object(svc,"CACHE",Path(d)),patch.object(segment,"_models",{}):
            response=self.client.get("/ready")
            self.assertEqual(response.status_code,503)
            self.assertFalse(response.json()["models_loaded"])
    def test_readiness_local_only(self):
        from supina_brain import segment
        with tempfile.TemporaryDirectory() as d,patch.object(svc,"CACHE",Path(d)),patch.object(segment,"_models",dict.fromkeys(("dp","dm","sp","sm"),object())),patch.dict(os.environ,{"SUPABASE_URL":"https://example.invalid","SUPABASE_KEY":"test"}):
            response=self.client.get("/ready")
            self.assertEqual(response.status_code,200)
            self.assertFalse(response.json()["live_backend_verified"])

    @patch.object(svc.httpx,"get")
    def test_auth_backend_500(self,get):
        get.return_value.status_code=500
        self.assertEqual(self.client.post("/enroll",json={"catch_id":"test"},headers={"Authorization":"Bearer test"}).status_code,503)
    @patch.object(svc,"_token",return_value="test")
    @patch.object(svc.httpx,"get")
    def test_enroll_backend_500(self,get,token):
        get.return_value.status_code=500
        self.assertEqual(self.client.post("/enroll",json={"catch_id":"test"}).status_code,503)

    @patch.object(svc,"identify")
    def test_partial_gallery(self,identify):
        identify.return_value=svc.IdentifyResult(is_new=True,candidates=[],model="test",gallery=1,gallery_requested=2,gallery_complete=False,took_ms=12)
        r=self.client.post("/v2/identify",data=self.data,files={"photo":("a.jpg",b"test","image/jpeg")}).json()
        self.assertEqual(r["status"],"incomplete_gallery")
        self.assertFalse(r["gallery_complete"])
        self.assertEqual(r["gallery_requested"],2)

    def test_inference_busy(self):
        lock=MagicMock()
        lock.acquire.return_value=False
        with patch.object(svc,"_lock",lock):
            with self.assertRaises(svc.HTTPException) as ctx:
                with svc._inference_slot():pass
            self.assertEqual(ctx.exception.status_code,503)
            self.assertEqual(ctx.exception.headers["Retry-After"],"5")
            lock.release.assert_not_called()
    def test_inference_releases_on_error(self):
        lock=MagicMock()
        lock.acquire.return_value=True
        with patch.object(svc,"_lock",lock):
            with self.assertRaises(ValueError):
                with svc._inference_slot():raise ValueError("failure")
            lock.release.assert_called_once()
