import os, unittest
from unittest.mock import patch,Mock
from fastapi.testclient import TestClient
from service import app as svc
from service.memory_store import Memory
OWNER="12345678-1234-4234-8234-123456789012"
OTHER="87654321-4321-4321-8321-210987654321"
class MemoryTests(unittest.TestCase):
    @patch("service.memory_store.httpx.get")
    def test_owner_filter(self,get):
        get.return_value.json.return_value=[]
        m=Memory("https://example.invalid","test-key")
        m.identities(OWNER,999,-1)
        p=get.call_args.kwargs["params"]
        self.assertEqual(p["owner_id"],"eq."+OWNER)
        self.assertEqual(p["limit"],100)
        self.assertEqual(p["offset"],0)
    @patch("service.memory_store.httpx.get")
    def test_cross_owner_observation_filter(self,get):
        get.return_value.json.return_value=[]
        Memory("https://example.invalid","test").observations(OWNER,OTHER)
        p=get.call_args.kwargs["params"]
        self.assertEqual(p["owner_id"],"eq."+OWNER)
        self.assertEqual(p["identity_id"],"eq."+OTHER)
    def test_disabled_default(self):
        with patch.dict(os.environ,{"BRAIN_MEMORY_ENABLED":"0"}):
            self.assertEqual(TestClient(svc.app).get("/v1/memory/identities").status_code,503)
    def test_auth_required(self):
        with patch.dict(os.environ,{"BRAIN_MEMORY_ENABLED":"1"}):
            self.assertEqual(TestClient(svc.app).get("/v1/memory/identities").status_code,401)
    def test_verified_owner_not_query(self):
        store=Mock();store.identities.return_value=[]
        with patch.dict(os.environ,{"BRAIN_MEMORY_ENABLED":"1"}),patch.object(svc,"_session",return_value=("token",OWNER)),patch.object(svc,"Memory",return_value=store):
            resp=TestClient(svc.app).get("/v1/memory/identities",params={"owner_id":OTHER},headers={"Authorization":"Bearer test"})
        self.assertEqual(resp.status_code,200)
        store.identities.assert_called_once_with(OWNER,100,0)

    def test_write_disabled(self):
        with patch.dict(os.environ,{"BRAIN_MEMORY_WRITES_ENABLED":"0"}):
            self.assertEqual(TestClient(svc.app).post("/v1/memory/observations/"+OTHER+"/confirm",json={}).status_code,503)
    def test_write_uses_verified_owner(self):
        store=Mock();store.confirm.return_value=OTHER
        with patch.dict(os.environ,{"BRAIN_MEMORY_ENABLED":"1","BRAIN_MEMORY_WRITES_ENABLED":"1"}),patch.object(svc,"_session",return_value=("token",OWNER)),patch.object(svc,"Memory",return_value=store):
            response=TestClient(svc.app).post("/v1/memory/observations/"+OTHER+"/confirm",json={"owner_id":OTHER},headers={"Authorization":"Bearer test"})
            self.assertEqual(response.status_code,200)
            self.assertEqual(store.confirm.call_args.args[0],OWNER)
