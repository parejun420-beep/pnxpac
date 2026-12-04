@echo off
setlocal
cd /d "%~dp0"

echo ============================================================
echo  WaveShield impact check - READ ONLY
echo ============================================================
echo.
echo  This reads server.cfg and resource manifests.
echo  It writes, moves, and deletes nothing.
echo.

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0CHECK-WAVESHIELD-IMPACT.ps1"
if errorlevel 1 goto :error

echo.
echo Done. Nothing was changed.
pause
exit /b 0

:error
echo.
echo The check reported an error. Read the text above.
pause
exit /b 1
