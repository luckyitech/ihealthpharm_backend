@echo off
REM ===================================================================
REM  4-ROLLBACK.bat  -  put the previous version back.
REM
REM  *** THIS TAKES THE SYSTEM OFFLINE FOR A FEW MINUTES. ***
REM
REM  Double-click it: it lists the backups and puts back the NEWEST one,
REM  which is the version that was live before the last 3-DEPLOY.
REM
REM  For an older one, give its name from the list:
REM      4-ROLLBACK.bat 20261206-084533
REM
REM  Database changes are not undone and do not need to be: they only
REM  add things, and the older version ignores them.
REM ===================================================================
setlocal
set "D=%~dp0"

echo.
powershell -ExecutionPolicy Bypass -File "%D%tomcat-rollback.ps1" -List
if errorlevel 1 goto end

echo.
if "%~1"=="" (
    echo   This will put back the NEWEST backup in the list above.
) else (
    echo   This will put back backup %~1
)
echo   The system will go OFFLINE for a few minutes.
echo.
set "ANSWER="
set /p "ANSWER=  Type ROLLBACK to continue: "
if /i not "%ANSWER%"=="ROLLBACK" goto cancelled

if "%~1"=="" (
    powershell -ExecutionPolicy Bypass -File "%D%tomcat-rollback.ps1"
) else (
    powershell -ExecutionPolicy Bypass -File "%D%tomcat-rollback.ps1" -Stamp "%~1"
)
goto end

:cancelled
echo.
echo   Cancelled. Nothing was changed.

:end
echo.
pause
