@echo off
rem List campus network service options (needs setup done + network)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0campus_tool.ps1" -Action services
echo.
pause
