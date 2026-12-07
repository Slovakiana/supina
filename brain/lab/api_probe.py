"""Public cloud probe. No private images, credentials, or identity writes."""
from pathlib import Path
import sys
import logging
import streamlit as st
from starlette.responses import JSONResponse
from starlette.routing import Route
from starlette.concurrency import run_in_threadpool
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))

def reply(data,status=200):
    return JSONResponse(data,status_code=status,headers={"Cache-Control":"no-store"})

async def health(request):
    return reply({"ok":True,"service":"supina-streamlit-probe","identification_enabled":False,"revision":"cloud-diagnostics-v3"})

async def capabilities(request):
    return reply({"api_version":2,"identification_enabled":False,"automatic_identity_write":False,"diagnostic":"synthetic_geometry_only","requires_auth_for_future_identification":True})

async def diagnostic(request):
    # No upload/body consumption or external calls, fixed small computation.
    try:
        from cloud_diagnostics import self_test
        result=await run_in_threadpool(self_test)
    except Exception as exc:
        logging.getLogger("supina.cloud").exception("Geometry diagnostic failed")
        return reply({"status":"runtime_error","error_type":type(exc).__name__},500)
    return reply(result,503 if result["status"]=="busy" else 200 if result["status"]=="ok" else 500)

async def image_diagnostic(request):
    try:
        from cloud_diagnostics import image_test,fixture_bytes
    except Exception as exc:
        logging.getLogger("supina.cloud").exception("Image diagnostic import failed")
        return reply({"status":"runtime_error","error_type":type(exc).__name__},500)
    expected=len(fixture_bytes())
    raw=bytearray()
    async for chunk in request.stream():
        if len(raw)+len(chunk)>expected:return reply({"status":"fixture_too_large"},413)
        raw.extend(chunk)
    result=await run_in_threadpool(image_test,bytes(raw))
    status={"ok":200,"busy":503,"fixture_required":400,"failed":500}[result["status"]]
    return reply(result,status)

async def auth_probe(request):
    # Fixed public sentinel only; never echo credentials or perform account lookup.
    if request.headers.get("authorization")!="Bearer supina-public-header-probe-v1":
        return reply({"status":"unauthorized","identification_enabled":False},401)
    return reply({"status":"ok","authorization_forwarded":True,"identification_enabled":False})

async def disabled_identify(request):
    return reply({"status":"identification_disabled","automatic_identity_write":False},503)

app=st.App(str(Path(__file__).with_name("app.py")),routes=[
    Route("/api/health",health,methods=["GET"]),
    Route("/healthz-supina",health,methods=["GET"]),
    Route("/api/capabilities",capabilities,methods=["GET"]),
    Route("/api/v2/capabilities",capabilities,methods=["GET"]),
    Route("/api/diagnostic",diagnostic,methods=["POST"]),
    Route("/api/diagnostic/image",image_diagnostic,methods=["POST"]),
    Route("/api/diagnostic/auth-header",auth_probe,methods=["POST"]),
    Route("/api/v2/identify",disabled_identify,methods=["POST"]),
])
