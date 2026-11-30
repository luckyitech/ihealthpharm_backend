# tomcat-deploy.ps1 - put a staged release into Tomcat (port 8080) on the Doc Pharma Server PC.
# TAKES THE APP OFFLINE FOR A FEW MINUTES. Run at closing time.
#
#   powershell -ExecutionPolicy Bypass -File H:\Ihealthpharm\src\ihealthpharm_backend\deploy\tomcat-deploy.ps1 -Check
#   powershell -ExecutionPolicy Bypass -File H:\Ihealthpharm\src\ihealthpharm_backend\deploy\tomcat-deploy.ps1
#
# -ReleaseDir defaults to the newest folder in H:\Ihealthpharm\releases (git-deploy.ps1 makes one).
# 1. checks the release   2. backs up the live WAR + frontend to backups\tomcat\<time>
# 3. force-ends Tomcat    4. puts in the new WAR + frontend   5. START_IHEALTH.bat   6. waits until it answers
# If it does not come up: tomcat-rollback.ps1. Never touches START_IHEALTH.bat, setenv.bat,
# H:\Ihealthpharm\JavaCode\application.properties or the database.

param([string]$ReleaseDir, [switch]$Check)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'tomcat-common.ps1')
trap { Say ('ERROR ' + $_); Say 'Tomcat may be stopped. Run tomcat-rollback.ps1'; exit 1 }

if (-not $ReleaseDir) {
    $newest = Get-ChildItem $ReleasesDir -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'Ihealthpharm-0.0.1-SNAPSHOT.war') } |
              Sort-Object CreationTime -Descending | Select-Object -First 1
    if (-not $newest) { Stop-Here "no release folder with a WAR in $ReleasesDir - run git-deploy.ps1 first" }
    $ReleaseDir = $newest.FullName
}
Say "=== DEPLOY $ReleaseDir to Tomcat $(if ($Check) { '(CHECK ONLY)' }) ==="

# 1. release present and sane
$newWar = Join-Path $ReleaseDir 'Ihealthpharm-0.0.1-SNAPSHOT.war'
$newFe  = Join-Path $ReleaseDir 'frontend'
if (-not (Test-Path $newWar)) { Stop-Here "new WAR not found: $newWar" }
if (-not (Test-Path (Join-Path $newFe 'index.html'))) { Stop-Here "new frontend not found: $newFe" }
$mainJs = Get-ChildItem $newFe -Filter 'main-es2015*.js' | Select-Object -First 1
if (-not $mainJs -or -not ([IO.File]::ReadAllText($mainJs.FullName).Contains('this.url="/ihealthpharmservice/"'))) {
    Stop-Here 'the new frontend does not use the relative address /ihealthpharmservice/ - wrong build for this PC.'
}
$ver = Join-Path $ReleaseDir 'VERSION.txt'
if (Test-Path $ver) { Get-Content $ver | ForEach-Object { Say "      $_" } }
Ok ("release found: WAR {0:N0} bytes, frontend {1}" -f (Get-Item $newWar).Length, $mainJs.Name)
if (-not (Test-Path $WarLive)) { Stop-Here "live WAR not found: $WarLive" }
if ((Get-Sha256 $newWar) -eq (Get-Sha256 $WarLive)) {
    Stop-Here 'this WAR is already the live one. Nothing to deploy (if the last deploy failed, use tomcat-rollback.ps1).'
}

if ($Check) {
    if (-not (Test-Path $StartBat)) { Stop-Here "start script not found: $StartBat" }
    $tp = Get-TomcatPid; if ($tp) { Ok "Tomcat is running, PID $tp" } else { Warn 'Tomcat is NOT running on 8080' }
    Ok ("free space on H: {0:N1} GB" -f ((Get-PSDrive H).Free / 1GB))
    Ok ("live WAR {0:N0} bytes, changed {1}" -f (Get-Item $WarLive).Length, (Get-Item $WarLive).LastWriteTime)
    Say '=== CHECK ONLY - nothing was changed. ==='
    exit 0
}

# 2. backup
$stamp  = Get-Date -Format 'yyyyMMdd-HHmmss'
$Backup = Join-Path $BackupRoot $stamp
New-Item -ItemType Directory -Force $Backup | Out-Null
Copy-Item $WarLive $Backup
Compress-Archive -Path (Join-Path $RootDir '*') -DestinationPath (Join-Path $Backup 'ROOT.zip')
"backup of the live Tomcat app before deploying $ReleaseDir" | Set-Content (Join-Path $Backup 'ABOUT.txt')
if (-not (Test-Path (Join-Path $Backup 'ROOT.zip'))) { Stop-Here 'frontend backup ROOT.zip is missing - not continuing.' }
Ok "backed up live WAR and frontend to $Backup"

# 3. stop
$oldPid = Get-TomcatPid
Stop-Tomcat

# 4. swap
Remove-Item $AppDir -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path $AppDir) { Stop-Here "could not remove the old unpacked backend folder $AppDir (file in use?). Tomcat is stopped: run tomcat-rollback.ps1." }
Copy-Item $newWar $WarLive -Force
Get-ChildItem $RootDir -Force | Remove-Item -Recurse -Force
Copy-Item (Join-Path $newFe '*') $RootDir -Recurse -Force
Ok 'new backend WAR and frontend are in place'

# 5 + 6. start and wait
if (Start-Tomcat $oldPid) {
    Say "=== DONE. Rollback point: $stamp"
    Say '    Check by hand: Ctrl+Shift+R, sign in (everyone is signed out once - expected),'
    Say '    test sale, sales receipt, Receipts-screen receipt, a report download. ==='
} else {
    Say '=== NOT UP. Look at the Tomcat window for the error, send a photo, then run tomcat-rollback.ps1 ==='
    exit 1
}
