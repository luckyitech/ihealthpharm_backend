@echo off
REM ===================================================================
REM  4-ROLLBACK.bat  -  go back to an earlier deployment.
REM
REM  *** THIS TAKES THE SYSTEM OFFLINE FOR A FEW MINUTES. ***
REM
REM  Every 3-DEPLOY saves the version that was live before it, in
REM  H:\Ihealthpharm\backups\tomcat. This file lists those backups,
REM  newest first, and puts one back: backend and frontend together.
REM
REM  Double-click it, then:
REM    - press Enter to go back to the NEWEST backup, which is the
REM      version that was live before the last deployment, or
REM    - type the name of an older backup from the list.
REM
REM  Database changes are not undone and do not need to be: they only
REM  add things, and the older version ignores them.
REM ===================================================================
setlocal
set "D=%~dp0"

echo.
powershell -ExecutionPolicy Bypass -File "%D%tomcat-rollback.ps1" -List
if errorlevel 1 goto end

set "STAMP=%~1"
if not "%STAMP%"=="" goto confirm
echo.
echo   Press Enter to put back the NEWEST backup in the list above,
echo   or type the name of an older one, for example 20261206-084533
echo.
set /p "STAMP=  Backup: "

:confirm
echo.
if "%STAMP%"=="" echo   Going back to: the NEWEST backup
if not "%STAMP%"=="" echo   Going back to: %STAMP%
echo   The system will go OFFLINE for a few minutes.
echo.
set "ANSWER="
set /p "ANSWER=  Type ROLLBACK to continue: "
if /i not "%ANSWER%"=="ROLLBACK" goto cancelled

if "%STAMP%"=="" powershell -ExecutionPolicy Bypass -File "%D%tomcat-rollback.ps1"
if not "%STAMP%"=="" powershell -ExecutionPolicy Bypass -File "%D%tomcat-rollback.ps1" -Stamp "%STAMP%"
goto end

:cancelled
echo.
echo   Cancelled. Nothing was changed.

:end
echo.
pause
