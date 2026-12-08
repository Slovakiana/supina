@echo off
rem Mozog beží: berie fotky z %USERPROFILE%\SupinaMozog\inbox, porovnáva, v noci sa učí.
cd /d "%~dp0.."
".venv-mozog\Scripts\python.exe" -m supina_home beh --hned
pause
