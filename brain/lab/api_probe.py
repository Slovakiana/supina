"""Non-sensitive Streamlit custom HTTP route compatibility probe."""
from pathlib import Path
import streamlit as st
from starlette.responses import JSONResponse
from starlette.routing import Route

async def health(request):
    return JSONResponse({"ok": True, "service": "supina-streamlit-probe", "identification_enabled": False}, headers={"Cache-Control": "no-store"})

app = st.App(str(Path(__file__).with_name("app.py")), routes=[Route("/api/health", health, methods=["GET"]), Route("/healthz-supina", health, methods=["GET"])])

