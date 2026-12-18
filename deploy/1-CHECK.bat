@echo off
REM ===================================================================
REM  1-CHECK.bat  -  look at everything, change nothing.
REM
REM  Safe at any time, including while staff are selling.
REM  Shows what is new on GitHub, which database changes are waiting,
REM  and whether a prepared release is ready to go live.
REM
REM  Just double-click it.
REM ===================================================================
setlocal
set "D=%~dp0"

echo.
echo ================================================================
echo   1. WHAT IS NEW ON GITHUB
echo ================================================================
powershell -ExecutionPolicy Bypass -File "%D%git-deploy.ps1" -Check

echo.
echo ================================================================
echo   2. DATABASE CHANGES WAITING
echo ================================================================
powershell -ExecutionPolicy Bypass -File "%D%migrate.ps1"

echo.
echo ================================================================
echo   3. THE PREPARED RELEASE
echo ================================================================
echo   If this says the WAR is already the live one, nothing new has
echo   been prepared yet: run 2-PREPARE first.
echo.
powershell -ExecutionPolicy Bypass -File "%D%tomcat-deploy.ps1" -Check

echo.
echo ================================================================
echo   Done. Nothing was changed.
echo ================================================================
echo.
pause
