@echo off
rem Show run status (read-only, safe to double-click anytime)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0campus_tool.ps1" -Action status
echo.
pause
