@echo off
rem Toggle background auto-login ON/OFF and show status (ASCII only)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0campus_tool.ps1" -Action toggle-run
echo.
pause
