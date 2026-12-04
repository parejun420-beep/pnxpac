@echo off
setlocal
cd /d "%~dp0"
title WaveShield VPS Fix

echo.
echo ============================================================
echo  WaveShield VPS cleanup
echo ============================================================
echo.
echo  STOP FXServer in txAdmin before you type APPLY.
echo.
echo  First this runs REPORT ONLY. Nothing is changed.
echo.

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0FIX-WAVESHIELD-VPS.ps1"
if errorlevel 1 goto end

echo.
set /p GO=Type APPLY to clean the server, or press Enter to stop: 
if /i not "%GO%"=="APPLY" goto end

echo.
echo  Applying cleanup...
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0FIX-WAVESHIELD-VPS.ps1" -Apply
if errorlevel 1 goto end

echo.
echo  Done. Start FXServer and check the console.
echo  It must show no WaveShield and no include.lua errors.
echo.

:end
echo.
pause
