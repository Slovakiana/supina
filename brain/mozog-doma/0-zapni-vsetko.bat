@echo off
rem Zapne vsetko naraz: mozog, panel (8501) a prezentaciu (8502) v samostatnych oknach.
rem Okna nechaj otvorene. Vypnutie: zavri ich.
cd /d "%~dp0.."
start "Supina - mozog" ".venv-mozog\Scripts\python.exe" -m supina_home beh --hned
start "Supina - panel" ".venv-mozog\Scripts\python.exe" -m supina_home panel
start "Supina - prezentacia" ".venv-mozog\Scripts\python.exe" -m supina_home prezentacia
timeout /t 8 /nobreak >nul
start "" http://127.0.0.1:8501
start "" http://127.0.0.1:8502/zive.html
