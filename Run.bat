@echo off
setlocal
cd /d "%~dp0"
title GameTune 2.0
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0GameTune.ps1"
if errorlevel 1 pause
endlocal
