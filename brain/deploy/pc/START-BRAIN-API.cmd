@echo off
rem Mozog Supiny na tomto PC: HTTP API pre appku (/v2) na 127.0.0.1:8600.
rem Navonok ho spristupni Tailscale Funnel (pozri README.md v tomto priecinku).
setlocal
if not defined SUPINA_HOME set "SUPINA_HOME=C:\Supina"
set "PY=%SUPINA_HOME%\supina\.venv\Scripts\python.exe"
if not exist "%PY%" (
  echo Python prostredie nenajdene: %PY%
  pause
  exit /b 1
)
set "HF_HOME=%SUPINA_HOME%\model-cache"
set "HF_HUB_OFFLINE=1"
set "TRANSFORMERS_OFFLINE=1"
set "HF_HUB_DISABLE_TELEMETRY=1"
set "DO_NOT_TRACK=1"
set "SUPABASE_URL=https://pspcrmvqmspfzxfzqrtd.supabase.co"
set "SUPABASE_KEY=sb_publishable_yUo7zs1AZF9zeedNZFBdDQ_K_9MGOjW"
set "BRAIN_CACHE=%SUPINA_HOME%\brain-state\prints"
set "BRAIN_ENCODER=%SUPINA_HOME%\models\carp-v1\weights.safetensors"
rem Lokalna treningova sada z potvrdenych verejnych ulovkov (krok 1 ucenia).
set "BRAIN_DATASET_DIR=%SUPINA_HOME%\brain-state\dataset"
set "BRAIN_WARMUP=1"
cd /d "%SUPINA_HOME%\supina\brain"
title Supina Brain API (port 8600)
"%PY%" -m uvicorn service.app:app --host 127.0.0.1 --port 8600 --workers 1
if errorlevel 1 pause
