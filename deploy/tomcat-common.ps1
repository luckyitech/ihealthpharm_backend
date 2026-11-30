# tomcat-common.ps1 - shared by git-deploy.ps1, tomcat-deploy.ps1 and tomcat-rollback.ps1.
# Not run directly. Paths are for the Doc Pharma Server PC as checked on 30 Nov 2026:
# staff use Tomcat on port 8080 (frontend in webapps\ROOT, backend webapps\ihealthpharmservice.war),
# started by START_IHEALTH.bat on the Desktop. The old backend on port 6009 is not used.

$Tomcat     = 'C:\Program Files\apache-tomcat-9.0.33'
$JavaHome   = 'C:\Program Files\Java\jdk1.8.0_301'
$StartBat   = 'C:\Users\Doc Pharma Server\Desktop\START_IHEALTH.bat'
$SrcDir     = 'H:\Ihealthpharm\src'
$ReleasesDir= 'H:\Ihealthpharm\releases'
$BackupRoot = 'H:\Ihealthpharm\backups\tomcat'
$Webapps    = Join-Path $Tomcat 'webapps'
$WarLive    = Join-Path $Webapps 'ihealthpharmservice.war'
$AppDir     = Join-Path $Webapps 'ihealthpharmservice'
$RootDir    = Join-Path $Webapps 'ROOT'
$LogDir     = 'H:\Ihealthpharm\deploy-logs'
$LogFile    = Join-Path $LogDir ('tomcat-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.log')
New-Item -ItemType Directory -Force $LogDir | Out-Null

function Say($msg)  { $line = (Get-Date -Format 'HH:mm:ss') + '  ' + $msg; Write-Host $line; Add-Content -Path $LogFile -Value $line }
function Ok($msg)   { Say ('OK    ' + $msg) }
function Warn($msg) { Say ('WARN  ' + $msg) }
function Stop-Here($msg) { Say ('STOP  ' + $msg); Say 'Nothing more was done. Send a photo of this window.'; exit 1 }

function Get-TomcatPid {
    $c = Get-NetTCPConnection -State Listen -LocalPort 8080 -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { return $c.OwningProcess } else { return $null }
}

function Stop-Tomcat {
    # Force-end ONLY the Tomcat process on 8080 (never trust shutdown.bat on this PC).
    # Unlike "taskkill /F /IM java.exe" this leaves any other java process alone.
    $tpid = Get-TomcatPid
    if (-not $tpid) { Ok 'Tomcat is not running (port 8080 free)'; return }
    $cmd = (Get-CimInstance Win32_Process -Filter "ProcessId=$tpid").CommandLine
    if ($cmd -notmatch 'catalina') { Stop-Here "port 8080 is held by PID $tpid, which is not Tomcat. Not touching it." }
    Say "stopping Tomcat: force-ending PID $tpid ..."
    Stop-Process -Id $tpid -Force
    for ($i = 0; $i -lt 20; $i++) { Start-Sleep 1; if (-not (Get-TomcatPid)) { break } }
    if (Get-TomcatPid) { Stop-Here 'Tomcat is still holding port 8080.' }
    Ok 'Tomcat stopped.'
}

function Start-Tomcat($oldPid) {
    if (-not (Test-Path $StartBat)) { Stop-Here "start script not found: $StartBat" }
    Say 'starting Tomcat with START_IHEALTH.bat ... (do NOT click inside the black Tomcat window - it freezes the app)'
    Start-Process -FilePath $StartBat -WorkingDirectory (Split-Path $StartBat)
    $deadline = (Get-Date).AddSeconds(240)
    $status = $null
    while ((Get-Date) -lt $deadline) {
        Start-Sleep 5
        try { $r = Invoke-WebRequest 'http://localhost:8080/ihealthpharmservice/' -UseBasicParsing -TimeoutSec 5; $status = $r.StatusCode }
        catch { if ($_.Exception.Response) { $status = [int]$_.Exception.Response.StatusCode.value__ } else { $status = $null } }
        if ($status -in 200, 401, 403) { break }
    }
    $newPid = Get-TomcatPid
    if ($status -in 200, 401, 403) {
        Ok "backend answers on 8080 (HTTP $status = up). Tomcat PID now $newPid (was $oldPid)."
        try { $f = Invoke-WebRequest 'http://localhost:8080/' -UseBasicParsing -TimeoutSec 10; Ok "frontend answers on 8080 (HTTP $($f.StatusCode))" } catch { Warn 'frontend did not answer on http://localhost:8080/' }
        return $true
    }
    Warn "backend did NOT come up within 4 minutes (last HTTP status: $status)."
    return $false
}

function Get-Sha256($path) { return (Get-FileHash -Algorithm SHA256 -Path $path).Hash }
