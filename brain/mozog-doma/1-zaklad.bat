@echo off
rem Naučí sieť základ na verejných fotkách kaprov (stiahne ~780 MB, raz).
cd /d "%~dp0.."
".venv-mozog\Scripts\python.exe" -m supina_home zaklad
pause
