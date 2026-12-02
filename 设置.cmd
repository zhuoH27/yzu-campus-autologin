@echo off
rem Setup wizard: portal URL / service name / interval / student ID + password (ASCII only)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0campus_tool.ps1" -Action setup
echo.
pause
