@echo off
REM ===================================================================
REM  2-PREPARE.bat  -  get the new version ready. Staff are NOT affected.
REM
REM  Safe during working hours: it pulls the deployment branch from
REM  GitHub, builds the backend, and puts the new backend and frontend
REM  in a release folder under H:\Ihealthpharm\releases.
REM  The running system is not touched and the database is not changed.
REM  Takes a few minutes.
REM
REM  Just double-click it. Then run 3-DEPLOY at closing time.
REM
REM  Everything below is one block on purpose: the pull can update this
REM  very file, and Windows must have read all of it before that happens.
REM ===================================================================
setlocal
set "D=%~dp0"

(
    echo.
    echo ================================================================
    echo   1. PULL FROM GITHUB AND BUILD
    echo ================================================================
    powershell -ExecutionPolicy Bypass -File "%D%git-deploy.ps1"
    if errorlevel 1 (
        echo.
        echo *** The build did not finish. Nothing was changed on the live system. ***
        echo *** Send a photo of this window.                                     ***
    ) else (
        echo.
        echo ================================================================
        echo   2. DATABASE CHANGES THAT 3-DEPLOY WILL APPLY
        echo ================================================================
        powershell -ExecutionPolicy Bypass -File "%D%migrate.ps1" -Up -DryRun
        echo.
        echo ================================================================
        echo   Ready. Run 3-DEPLOY at closing time.
        echo ================================================================
    )
    echo.
    pause
    exit /b
)
