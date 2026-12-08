@echo off
rem Ovládací panel v prehliadači: http://127.0.0.1:8501 (len tento počítač).
cd /d "%~dp0.."
start "" http://127.0.0.1:8501
".venv-mozog\Scripts\python.exe" -m supina_home panel
pause
