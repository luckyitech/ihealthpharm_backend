@echo off
REM ===================================================================
REM  3-DEPLOY.bat  -  put the prepared release live.
REM
REM  *** THIS TAKES THE SYSTEM OFFLINE FOR A FEW MINUTES. ***
REM  Run it at closing time, with nobody in the middle of a sale.
REM  Run 2-PREPARE first.
REM
REM  What it does, in order:
REM    1. applies the waiting database changes (asks you to type MIGRATE)
REM    2. backs up the live backend and frontend
REM    3. stops Tomcat, puts in the new backend and frontend, starts it
REM    4. waits until the system answers again
REM
REM  If anything goes wrong: 4-ROLLBACK.
REM  Do NOT click inside the Tomcat window that opens.
REM ===================================================================
setlocal
set "D=%~dp0"

echo.
echo ================================================================
echo   CHECKING THE PREPARED RELEASE
echo ================================================================
powershell -ExecutionPolicy Bypass -File "%D%tomcat-deploy.ps1" -Check
if errorlevel 1 goto notready

echo.
echo   The system will go OFFLINE for a few minutes.
echo   Make sure nobody is in the middle of a sale.
echo.
set "ANSWER="
set /p "ANSWER=  Type DEPLOY to continue: "
if /i not "%ANSWER%"=="DEPLOY" goto cancelled

echo.
echo ================================================================
echo   1. DATABASE CHANGES
echo ================================================================
powershell -ExecutionPolicy Bypass -File "%D%migrate.ps1" -Up
if errorlevel 1 goto migratefailed

REM A change marked "must be run by a person" leaves something pending.
REM The new version must not go live before the database is complete.
powershell -ExecutionPolicy Bypass -File "%D%migrate.ps1" | findstr /C:"pending: 0" >nul
if errorlevel 1 goto pending

echo.
echo ================================================================
echo   2. NEW BACKEND AND FRONTEND
echo ================================================================
powershell -ExecutionPolicy Bypass -File "%D%tomcat-deploy.ps1"
if errorlevel 1 goto deployfailed

echo.
echo ================================================================
echo   DONE. Now check by hand:
echo     - press Ctrl+Shift+R in the browser and sign in
echo     - make a test sale and print its receipt
echo     - print a receipt from the Receipts screen
echo     - download one report
echo ================================================================
goto end

:notready
echo.
echo *** Nothing to deploy, or the release is not ready. Read the message above. ***
echo *** Run 2-PREPARE first. Nothing was changed.                                ***
goto end

:cancelled
echo.
echo   Cancelled. Nothing was changed.
goto end

:migratefailed
echo.
echo *** The database step stopped. The live system was NOT replaced. ***
echo *** Send a photo of this window.                                 ***
goto end

:pending
echo.
echo *** A database change is still waiting, so the new version was NOT put live. ***
echo *** Run 1-CHECK and send a photo of the DATABASE CHANGES part.               ***
goto end

:deployfailed
echo.
echo *** The deployment did not finish. Run 4-ROLLBACK to put the old version back. ***

:end
echo.
pause
