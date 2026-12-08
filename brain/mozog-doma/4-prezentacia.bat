@echo off
rem Prezentacia na celu obrazovku (televizor, projektor): http://127.0.0.1:8502/zive.html
rem V prehliadaci stlac F11. Sipky menia karty.
cd /d "%~dp0.."
start "" http://127.0.0.1:8502/zive.html
".venv-mozog\Scripts\python.exe" -m supina_home prezentacia
pause
