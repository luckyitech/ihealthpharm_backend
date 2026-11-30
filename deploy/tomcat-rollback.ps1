# tomcat-rollback.ps1 - put back the Tomcat backend and frontend from a backup tomcat-deploy.ps1 made.
#
#   powershell -ExecutionPolicy Bypass -File H:\Ihealthpharm\src\ihealthpharm_backend\deploy\tomcat-rollback.ps1 -List
#   powershell -ExecutionPolicy Bypass -File H:\Ihealthpharm\src\ihealthpharm_backend\deploy\tomcat-rollback.ps1
#   powershell -ExecutionPolicy Bypass -File H:\Ihealthpharm\src\ihealthpharm_backend\deploy\tomcat-rollback.ps1 -Stamp 20261130-201500
#
# Without -Stamp it uses the NEWEST backup in H:\Ihealthpharm\backups\tomcat (made by the last deploy).
# Database migrations are not undone and do not need to be: they only add tables/columns and the
# old version ignores them. START_IHEALTH.bat, setenv.bat and the properties file are not touched.

param([string]$Stamp, [switch]$List)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'tomcat-common.ps1')
trap { Say ('ERROR ' + $_); Say 'Send a photo of this window.'; exit 1 }

$all = @(Get-ChildItem $BackupRoot -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
if ($List -or $all.Count -eq 0) {
    if ($all.Count -eq 0) { Stop-Here "no backups in $BackupRoot" }
    Say 'rollback points (newest first):'
    foreach ($b in $all) {
        $w = Join-Path $b.FullName 'ihealthpharmservice.war'
        $about = Join-Path $b.FullName 'ABOUT.txt'
        Say ("  {0}   WAR {1:N0} bytes   {2}" -f $b.Name, (Get-Item $w -ErrorAction SilentlyContinue).Length, $(if (Test-Path $about) { Get-Content $about -First 1 }))
    }
    exit 0
}
if ($Stamp) { $Backup = Join-Path $BackupRoot $Stamp } else { $Backup = $all[0].FullName }
Say "=== ROLLBACK Tomcat to backup $Backup ==="

$oldWar = Join-Path $Backup 'ihealthpharmservice.war'
$oldFe  = Join-Path $Backup 'ROOT.zip'
if (-not (Test-Path $oldWar)) { Stop-Here "backup WAR not found: $oldWar" }
if (-not (Test-Path $oldFe))  { Stop-Here "backup frontend not found: $oldFe" }
Ok ("backup found: WAR {0:N0} bytes, ROOT.zip {1:N0} bytes" -f (Get-Item $oldWar).Length, (Get-Item $oldFe).Length)

$oldPid = Get-TomcatPid
Stop-Tomcat

Remove-Item $AppDir -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path $AppDir) { Stop-Here "could not remove $AppDir (file in use?). Close any window open on that folder and run this again." }
Copy-Item $oldWar $WarLive -Force
Get-ChildItem $RootDir -Force | Remove-Item -Recurse -Force
Expand-Archive -Path $oldFe -DestinationPath $RootDir -Force
Ok 'previous backend WAR and frontend restored'

if (Start-Tomcat $oldPid) {
    Say '=== ROLLED BACK. Staff press Ctrl+Shift+R once and sign in again. ==='
} else {
    Say '=== Tomcat did not come back. Send a photo of the Tomcat window. ==='
    exit 1
}
