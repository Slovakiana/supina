"""Server-only access to the staged Supabase AI memory.
Never expose service credentials to clients. Owner is derived from verified auth,
not from request body. This module does not apply migrations.
"""
import os
from uuid import UUID
import httpx

class MemoryUnavailable(RuntimeError):
    pass

class Memory:
    def __init__(self,url=None,key=None):
        self.url=(url or os.environ.get("SUPABASE_URL","")).rstrip("/")
        self.key=key or os.environ.get("SUPABASE_SERVICE_ROLE_KEY","")
        if not self.url.startswith("https://") or not self.key:
            raise MemoryUnavailable("Memory service is not configured")

    def _headers(self):
        return {"apikey":self.key,"Authorization":"Bearer "+self.key,
                "Accept-Profile":"supina_ai","Content-Profile":"supina_ai"}

    def _get(self,table,owner,params):
        if table not in ("identities","observations","fingerprints","feedback"):
            raise ValueError("Unsupported memory table")
        owner=str(UUID(str(owner)))
        query={**params,"owner_id":"eq."+owner}
        try:
            r=httpx.get(self.url+"/rest/v1/"+table,params=query,headers=self._headers(),timeout=15)
            r.raise_for_status()
            rows=r.json()
            if not isinstance(rows,list): raise ValueError("Invalid response")
            return rows
        except (httpx.HTTPError,ValueError) as e:
            raise MemoryUnavailable("Memory read failed") from e

    def identities(self,owner,limit=100,offset=0):
        return self._get("identities",owner,{"select":"id,species,created_at","order":"created_at.desc,id","limit":min(max(int(limit),1),100),"offset":max(int(offset),0)})

    def observations(self,owner,identity,limit=100,offset=0):
        return self._get("observations",owner,{"select":"id,identity_id,species,anatomical_side,status,training_consent,created_at","identity_id":"eq."+str(UUID(str(identity))),"status":"eq.confirmed","order":"created_at.desc,id","limit":min(max(int(limit),1),100),"offset":max(int(offset),0)})

    def confirm(self,owner,observation,identity=None):
        body={"p_owner":str(UUID(str(owner))),"p_observation":str(UUID(str(observation))),"p_identity":str(UUID(str(identity))) if identity else None}
        try:
            r=httpx.post(self.url+"/rest/v1/rpc/confirm_observation",json=body,headers=self._headers(),timeout=15)
            r.raise_for_status()
            return str(UUID(str(r.json())))
        except (httpx.HTTPError,ValueError) as e:
            raise MemoryUnavailable("Memory confirmation failed") from e
