<#
    lib.ps1 - shared by migrate.ps1, deploy-ihealth.ps1 and rollback-ihealth.ps1.
    Dot-source it:  . (Join-Path $PSScriptRoot 'lib.ps1')

    Nothing in here is specific to a release or a machine. Machine paths come
    from a config file (config.pc.ps1, config.hostafrica.ps1, ...).
#>

# No Set-StrictMode here on purpose: these scripts have to run under the
# Windows PowerShell 5.1 that ships with Windows 10, and strict mode turns
# absent hashtable keys into terminating errors on a live server.

# ---------------------------------------------------------------- output
function Write-Step { param([string] $Text) Write-Host "`n==> $Text" -ForegroundColor Cyan }
function Write-Ok   { param([string] $Text) Write-Host "    OK    $Text" -ForegroundColor Green }
function Write-Skip { param([string] $Text) Write-Host "    --    $Text" -ForegroundColor DarkGray }
function Write-Warn { param([string] $Text) Write-Host "    !     $Text" -ForegroundColor Yellow }
function Fail       { param([string] $Text) Write-Host "`nSTOPPED: $Text" -ForegroundColor Red; exit 1 }

function Confirm-Or-Exit {
    param([string] $Word, [string] $Prompt = '    Type {0} to continue')
    $answer = Read-Host ($Prompt -f $Word)
    if ($answer -ne $Word) { Fail 'Cancelled.' }
}

# ---------------------------------------------------------------- config
function Import-DeployConfig {
    param([Parameter(Mandatory = $true)][string] $Path)

    if (-not (Test-Path $Path)) { Fail "Config file not found: $Path" }

    $cfg = & $Path
    if ($cfg -isnot [hashtable]) { Fail "$Path did not return a hashtable." }

    $required = @('Name','WarDir','WarName','BackendPort','BackendControl','StartupWaitSec',
                  'FrontendDir','ExpectedApiUrl','Schema','MysqlExe','MysqlDump','MysqlCnf',
                  'BackupDir','LogDir')
    $missing = $required | Where-Object { -not $cfg.ContainsKey($_) }
    if ($missing) { Fail "$Path is missing: $($missing -join ', ')" }

    if ($cfg.BackendControl -notin @('bat','pm2')) {
        Fail "BackendControl must be 'bat' or 'pm2', not '$($cfg.BackendControl)'."
    }
    if ($cfg.BackendControl -eq 'bat' -and -not $cfg.StartBat) { Fail "BackendControl 'bat' needs StartBat." }
    if ($cfg.BackendControl -eq 'pm2' -and -not $cfg.Pm2AppName) { Fail "BackendControl 'pm2' needs Pm2AppName." }

    New-Item -ItemType Directory -Force -Path $cfg.LogDir, $cfg.BackupDir | Out-Null
    return $cfg
}

# ---------------------------------------------------------------- mysql
function Invoke-MysqlScalar {
    param([hashtable] $Cfg, [Parameter(Mandatory = $true)][string] $Sql)
    $out = & $Cfg.MysqlExe "--defaults-extra-file=$($Cfg.MysqlCnf)" -N -B -e $Sql $Cfg.Schema 2>&1
    if ($LASTEXITCODE -ne 0) { Fail "Query failed:`n$($out | Out-String)" }
    if (-not $out) { return '' }
    return ([string]($out | Select-Object -First 1)).Trim()
}

function Invoke-MysqlNonQuery {
    param([hashtable] $Cfg, [Parameter(Mandatory = $true)][string] $Sql)
    $out = & $Cfg.MysqlExe "--defaults-extra-file=$($Cfg.MysqlCnf)" -e $Sql $Cfg.Schema 2>&1
    if ($LASTEXITCODE -ne 0) { Fail "Statement failed:`n$($out | Out-String)" }
}

function Invoke-MysqlFile {
    # Returns @{ Code = <exit code>; Text = <combined output> }. Does not throw.
    param([hashtable] $Cfg, [Parameter(Mandatory = $true)][string] $Path)
    $cmd = '"{0}" --defaults-extra-file="{1}" --show-warnings {2} < "{3}" 2>&1' `
           -f $Cfg.MysqlExe, $Cfg.MysqlCnf, $Cfg.Schema, $Path
    $out = cmd /c $cmd
    return @{ Code = $LASTEXITCODE; Text = (($out | Out-String).Trim()) }
}

function Test-MysqlReachable {
    param([hashtable] $Cfg)
    foreach ($p in @($Cfg.MysqlExe, $Cfg.MysqlCnf)) {
        if (-not (Test-Path $p)) { Fail "Not found: $p" }
    }
    $db = Invoke-MysqlScalar -Cfg $Cfg -Sql 'SELECT DATABASE();'
    if ($db -ne $Cfg.Schema) { Fail "Connected to '$db', expected '$($Cfg.Schema)'." }
    return $db
}

function Get-SchemaTables {
    # Tables that currently exist, as a hashtable for quick lookups.
    param([hashtable] $Cfg)
    $rows = & $Cfg.MysqlExe "--defaults-extra-file=$($Cfg.MysqlCnf)" -N -B `
              -e 'SELECT TABLE_NAME FROM information_schema.TABLES WHERE TABLE_SCHEMA = DATABASE();' `
              $Cfg.Schema 2>&1
    if ($LASTEXITCODE -ne 0) { Fail "Could not list tables:`n$($rows | Out-String)" }
    $set = @{}
    foreach ($r in $rows) { $n = ([string]$r).Trim(); if ($n) { $set[$n] = $true } }
    return $set
}

function New-DatabaseDump {
    <#
      Three shapes, cheapest first:

        -Tables a,b,c      dump ONLY those tables. Use before migrations: the
                           affected tables are usually tiny, so this is seconds.
        -ExcludeTables x   dump everything except those. Use before a deploy, to
                           skip scratch tables that are regenerated anyway.
        neither            dump the whole schema.

      -Tables and -ExcludeTables are mutually exclusive.
    #>
    param(
        [hashtable] $Cfg,
        [string]    $Label = 'backup',
        [string[]]  $Tables,
        [string[]]  $ExcludeTables,
        [switch]    $NoRoutines       # routines belong with a whole-schema dump
    )

    if (-not (Test-Path $Cfg.MysqlDump)) { Fail "mysqldump not found at $($Cfg.MysqlDump)" }
    if ($Tables -and $ExcludeTables)     { Fail 'Give -Tables or -ExcludeTables, not both.' }

    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $path  = Join-Path $Cfg.BackupDir "$Label-$($Cfg.Schema)-$stamp.sql"

    # not $args - that is a PowerShell automatic variable
    # --no-tablespaces: since MySQL 8.0.21 dumping tablespace info needs the global
    # PROCESS privilege, which the least-privilege app user (ihp_deploy) does not
    # have. Without it mysqldump fails with 'Access denied'. Data is unaffected.
    $dumpArgs = @('--single-transaction','--no-tablespaces')
    if (-not $NoRoutines -and -not $Tables) { $dumpArgs += @('--routines','--triggers','--events') }

    if ($Tables) {
        if ($Tables.Count -eq 0) { Fail 'No tables to dump were given.' }
        Write-Host ("    dumping {0} table(s): {1}" -f $Tables.Count, ($Tables -join ', '))
        $target = '{0} {1}' -f $Cfg.Schema, ($Tables -join ' ')
    }
    elseif ($ExcludeTables) {
        foreach ($t in $ExcludeTables) { $dumpArgs += "--ignore-table=$($Cfg.Schema).$t" }
        Write-Host ("    dumping the schema, skipping {0} table(s) ..." -f $ExcludeTables.Count)
        $target = $Cfg.Schema
    }
    else {
        Write-Host '    dumping the whole schema (this takes a while) ...'
        $target = $Cfg.Schema
    }

    $cmd = '"{0}" --defaults-extra-file="{1}" {2} {3} > "{4}"' `
           -f $Cfg.MysqlDump, $Cfg.MysqlCnf, ($dumpArgs -join ' '), $target, $path
    cmd /c $cmd
    if ($LASTEXITCODE -ne 0) { Fail "mysqldump failed with exit code $LASTEXITCODE." }

    $bytes = (Get-Item $path).Length
    if ($bytes -lt 1KB) { Fail "The dump is only $bytes bytes - something went wrong." }
    Write-Ok ('-> {0}  ({1:N1} MB)' -f $path, ($bytes / 1MB))
    return $path
}

# ---------------------------------------------------------------- backend
function Get-BackendPid {
    param([hashtable] $Cfg)
    $line = netstat -ano |
            Select-String -Pattern ":$($Cfg.BackendPort)\s" |
            Select-String -Pattern 'LISTENING' |
            Select-Object -First 1
    if (-not $line) { return $null }
    $parts = ($line.ToString() -split '\s+') | Where-Object { $_ -ne '' }
    return [int] $parts[-1]
}

function Test-BackendListening {
    param([hashtable] $Cfg)
    return [bool] (Test-NetConnection -ComputerName '127.0.0.1' -Port $Cfg.BackendPort `
                   -InformationLevel Quiet -WarningAction SilentlyContinue)
}

function Stop-Backend {
    param([hashtable] $Cfg)
    if ($Cfg.BackendControl -eq 'pm2') {
        & pm2 stop $Cfg.Pm2AppName
        if ($LASTEXITCODE -ne 0) { Fail "pm2 stop $($Cfg.Pm2AppName) failed." }
        Start-Sleep -Seconds 3
        Write-Ok "pm2 stopped $($Cfg.Pm2AppName)"
        return
    }

    $backendPid = Get-BackendPid -Cfg $Cfg
    if (-not $backendPid) { Write-Ok 'already stopped'; return }

    $proc = Get-Process -Id $backendPid -ErrorAction SilentlyContinue
    if ($proc -and $proc.ProcessName -ne 'java') {
        Fail "Port $($Cfg.BackendPort) is held by '$($proc.ProcessName)' (PID $backendPid), not java. Stopping here."
    }
    Stop-Process -Id $backendPid -Force

    $deadline = (Get-Date).AddSeconds(60)
    while ((Get-Date) -lt $deadline) {
        if (-not (Test-BackendListening -Cfg $Cfg)) {
            Write-Ok "stopped (PID $backendPid), port $($Cfg.BackendPort) free"
            return
        }
        Start-Sleep -Seconds 2
    }
    Fail "Port $($Cfg.BackendPort) is still held after 60s. Check by hand before retrying."
}

function Start-Backend {
    param([hashtable] $Cfg)
    if ($Cfg.BackendControl -eq 'pm2') {
        # --update-env is not optional: a plain restart ignores a changed env block.
        & pm2 restart $Cfg.Pm2AppName --update-env
        if ($LASTEXITCODE -ne 0) { Fail "pm2 restart $($Cfg.Pm2AppName) failed." }
        & pm2 save | Out-Null
    } else {
        Start-Process -FilePath $Cfg.StartBat -WorkingDirectory $Cfg.WarDir | Out-Null
    }

    Write-Host "    waiting up to $($Cfg.StartupWaitSec)s for port $($Cfg.BackendPort) " -NoNewline
    $deadline = (Get-Date).AddSeconds($Cfg.StartupWaitSec)
    while ((Get-Date) -lt $deadline) {
        if (Test-BackendListening -Cfg $Cfg) {
            Write-Host ''
            $newPid = Get-BackendPid -Cfg $Cfg
            Write-Ok "listening on $($Cfg.BackendPort) (PID $newPid)"
            return $true
        }
        Write-Host '.' -NoNewline
        Start-Sleep -Seconds 3
    }
    Write-Host ''
    return $false
}
