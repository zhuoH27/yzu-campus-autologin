@echo off
rem One-click: open config GUI (student ID / password / ISP) then auto login + register task (ASCII only)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0campus_tool.ps1" -Action run
echo.
pause
