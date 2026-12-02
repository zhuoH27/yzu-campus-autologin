@echo off
rem Toggle auto-login at Windows logon ON/OFF and show status (ASCII only)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0campus_tool.ps1" -Action toggle-autostart
echo.
pause
