@echo off
setlocal
cd /d "%~dp0"

echo ============================================================
echo  WaveShield startup-order fix
echo ============================================================
echo.
echo  Stop FXServer in txAdmin before typing APPLY.
echo.

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0FIX-WAVESHIELD-ORDER.ps1"
if errorlevel 1 goto :error

echo.
set /p CONFIRM=Type APPLY to move WaveShield first, or press Enter to cancel: 
if /i not "%CONFIRM%"=="APPLY" goto :cancelled

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0FIX-WAVESHIELD-ORDER.ps1" -Apply
if errorlevel 1 goto :error

echo.
echo Done. Start FXServer and read the client log.
pause
exit /b 0

:cancelled
echo.
echo Cancelled. Nothing changed.
pause
exit /b 0

:error
echo.
echo The script reported an error. Read the text above. Nothing else was changed.
pause
exit /b 1
