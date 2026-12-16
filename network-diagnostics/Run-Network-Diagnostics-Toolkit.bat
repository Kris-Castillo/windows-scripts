@echo off
setlocal
title Network Diagnostics Toolkit Launcher

:: Ask for administrator rights if we don't have them (needed for flushing DNS)
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo Requesting administrator rights...
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

:: Make sure the PowerShell script is in the same folder as this file
if not exist "%~dp0Network-Diagnostics-Toolkit.ps1" (
    echo Could not find Network-Diagnostics-Toolkit.ps1 in:
    echo %~dp0
    echo.
    echo Put both files in the same folder and try again.
    pause
    exit /b 1
)

:: Run the toolkit, bypassing the execution policy for this run only
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Network-Diagnostics-Toolkit.ps1"

echo.
pause
