@echo off
rem One-click uninstall: remove scheduled task + credential + config/logs, then delete this folder (ASCII only)
rem Self-delete is done by plain cmd (temp cleanup.bat + rd): hidden PowerShell spawns get blocked by security software
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0campus_tool.ps1" -Action uninstall
if errorlevel 1 goto :cancelled
set "TARGET=%~dp0"
if "%TARGET:~-1%"=="\" set "TARGET=%TARGET:~0,-1%"
set "CLEANUP=%TEMP%\yzu_campus_cleanup.bat"
(
echo @echo off
echo ping -n 6 127.0.0.1 ^>nul
echo rd /s /q "%TARGET%"
echo del "%%~f0"
) > "%CLEANUP%"
cd /d "%TEMP%"
start "" /min cmd /c "%CLEANUP%"
echo.
echo Uninstall done. This folder will be deleted in a few seconds.
exit /b 0
:cancelled
echo.
pause
