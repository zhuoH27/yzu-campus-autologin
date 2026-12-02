@echo off
rem One-click: setup if needed + login now + ensure task registered (ASCII only, encoding-safe)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0campus_tool.ps1" -Action run
echo.
pause
