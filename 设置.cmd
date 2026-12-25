@echo off
rem Setup GUI: student ID / password / ISP + folded advanced options (ASCII only)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0campus_tool.ps1" -Action setup
echo.
pause
