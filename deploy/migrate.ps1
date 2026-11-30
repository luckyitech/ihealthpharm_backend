<#
    migrate.ps1 - database migrations, tracked.

    The database records which migration files it has run, in a table called
    schema_migrations. From then on nobody maintains a list by hand: drop a new
    .sql file in, add it to migrations.order, and -Up applies whatever is
    pending. This works for every release from now on, on any server.

    ACTIONS (one per run; -Status is the default)
      -Status                  what is applied, pending, manual or changed
      -Up                      apply everything pending, in order
      -Adopt a.sql,b.sql       record as applied WITHOUT running - for files the
                               database already has from before tracking existed
      -MarkApplied c.sql       record a manual migration you have just run yourself
      -InitOnly                just create schema_migrations and stop

    ORDER AND MANUAL FILES
    Put a file called migrations.order next to the .sql files:

        # one filename per line, in the order they must run
        credit_allocation_schema.sql
        credit_allocation_reversal.sql
        !employee_credentials_unique_username.sql
        two_factor_schema.sql

    A leading ! means "a person must run this one". -Up stops when it reaches a
    pending ! file and tells you what to do; you run it, then -MarkApplied it,
    then -Up again carries on.

    Without migrations.order, files are taken in plain filename order. That is
    fine if you name them 001_x.sql, 002_y.sql; it is not fine for the existing
    names, so the manifest matters here.

    FIRST RUN ON AN EXISTING DATABASE
    The PC already has migrations applied but no tracking table. Run
    check-migrations.sql once to see which, then adopt exactly those:

        .\migrate.ps1 -Config .\config.pc.ps1 -SqlDir <db folder> `
                      -Adopt credit_allocation_schema.sql,credit_allocation_reversal.sql

    Adopting records them as done without running them. Get this wrong in the
    optimistic direction and -Up will skip a migration the database never had.

    EXAMPLES
      .\migrate.ps1 -Config .\config.pc.ps1 -SqlDir H:\Ihealthpharm\releases\current\database
      .\migrate.ps1 -Config .\config.pc.ps1 -SqlDir ... -Up -DryRun
      .\migrate.ps1 -Config .\config.pc.ps1 -SqlDir ... -Up
#>

[CmdletBinding(DefaultParameterSetName = 'Status')]
param(
    # Defaults to config.pc.ps1 beside this script, so on the PC you can just
    # run .\migrate.ps1 with no arguments at all.
    [string] $Config,

    # Defaults to the repo's backend\database folder (this script lives in <repo>\deploy).
    [string] $SqlDir,

    [Parameter(ParameterSetName = 'Status')]      [switch]   $Status,
    [Parameter(ParameterSetName = 'Up')]          [switch]   $Up,
    [Parameter(ParameterSetName = 'Adopt')]       [string[]] $Adopt,
    [Parameter(ParameterSetName = 'MarkApplied')] [string[]] $MarkApplied,
    [Parameter(ParameterSetName = 'InitOnly')]    [switch]   $InitOnly,

    [switch] $DryRun,

    # Skip the safety dump before -Up. Only sensible if you just took one.
    [switch] $NoDump,

    # Proceed even though an applied migration's file has changed on disk.
    [switch] $IgnoreChecksums
)

# Resolved here, not in param(): Windows PowerShell 5.1 leaves $PSScriptRoot empty in
# parameter defaults when started with -File.
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $Config) { $Config = Join-Path $here 'config.pc.ps1' }
if (-not $SqlDir) { $SqlDir = Join-Path $here '..\backend\database' }

. (Join-Path $here 'lib.ps1')

$ErrorActionPreference = 'Stop'

# MySQL errors that mean "this object is already there".
$AlreadyAppliedCodes = '1050|1060|1061|1304'

$cfg   = Import-DeployConfig -Path $Config
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
Start-Transcript -Path (Join-Path $cfg.LogDir "migrate-$stamp.log") | Out-Null

try {
    Write-Host "iHealth migrations  -  $($cfg.Name)  -  $stamp" -ForegroundColor White
    if ($DryRun) { Write-Warn 'DRY RUN - nothing will be changed.' }

    if (-not (Test-Path $SqlDir)) { Fail "SQL folder not found: $SqlDir" }
    Test-MysqlReachable -Cfg $cfg | Out-Null
    Write-Ok "connected to '$($cfg.Schema)' on $($cfg.Name)"

    # ------------------------------------------------------------ tracking table
    # -Status never writes to the database. That matters: you should be able to
    # look at a live system during trading hours without changing anything.
    $trackingSql = @'
CREATE TABLE IF NOT EXISTS schema_migrations (
  FILENAME    varchar(190) NOT NULL,
  CHECKSUM    char(64)     NOT NULL,
  APPLIED_TS  datetime     NOT NULL,
  APPLIED_BY  varchar(100) NOT NULL,
  DURATION_MS int          NOT NULL DEFAULT 0,
  MODE        varchar(10)  NOT NULL,
  PRIMARY KEY (FILENAME)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
'@

    $tracking = [int] (Invoke-MysqlScalar -Cfg $cfg -Sql @'
SELECT COUNT(*) FROM information_schema.TABLES
 WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'schema_migrations';
'@)

    if ($PSCmdlet.ParameterSetName -eq 'Status') {
        if ($tracking -eq 0) {
            Write-Warn 'schema_migrations does not exist yet, so nothing is recorded.'
            Write-Warn 'This read-only check has NOT created it. Use -InitOnly, -Adopt or -Up for that.'
        }
    }
    else {
        if ($tracking -eq 0) {
            if ($DryRun) {
                Write-Warn 'schema_migrations would be created (dry run - not creating it).'
            } else {
                Invoke-MysqlNonQuery -Cfg $cfg -Sql $trackingSql
                Write-Ok 'created schema_migrations'
            }
        }
    }

    if ($InitOnly) {
        Write-Ok 'schema_migrations is present.'
        exit 0
    }

    # ------------------------------------------------------------ helpers
    function Assert-SafeName {
        param([string] $Name)
        if ($Name -notmatch '^[A-Za-z0-9._-]+$') {
            Fail "Refusing to handle the filename '$Name' - letters, digits, dot, dash and underscore only."
        }
    }

    function Get-AppliedMap {
        # No table yet (a -Status run on a server that has never been migrated).
        if ($tracking -eq 0) { return @{} }

        $rows = & $cfg.MysqlExe "--defaults-extra-file=$($cfg.MysqlCnf)" -N -B `
                  -e 'SELECT FILENAME, CHECKSUM, MODE, APPLIED_TS FROM schema_migrations;' $cfg.Schema 2>&1
        if ($LASTEXITCODE -ne 0) { Fail "Could not read schema_migrations:`n$($rows | Out-String)" }
        $map = @{}
        foreach ($r in $rows) {
            $line = [string] $r
            if (-not $line.Trim()) { continue }
            $p = $line -split "`t"
            if ($p.Count -ge 4) {
                $map[$p[0]] = @{ Checksum = $p[1]; Mode = $p[2]; When = $p[3] }
            }
        }
        return $map
    }

    function Get-Checksum {
        param([string] $Path)
        return (Get-FileHash -Path $Path -Algorithm SHA256).Hash.ToLower()
    }

    function Get-AffectedTables {
        <#
          Which existing tables would these migration files touch?

          Backing up the whole schema before an additive migration is waste: on
          this server that is 26 GB, almost all of it scratch tables the
          migrations never go near. What actually needs saving is the handful of
          tables a migration ALTERs or writes rows into - and only those that
          already exist, since a brand new table has nothing to lose.

          This is a text scan, so it is a good guess rather than a guarantee.
          The list is printed before anything runs, so you can see what it found.
        #>
        param([string[]] $Paths, [hashtable] $Existing)

        $patterns = @(
            'ALTER\s+TABLE\s+`?([A-Za-z0-9_]+)`?'
            'UPDATE\s+`?([A-Za-z0-9_]+)`?'
            'INSERT\s+INTO\s+`?([A-Za-z0-9_]+)`?'
            'DELETE\s+FROM\s+`?([A-Za-z0-9_]+)`?'
            'DROP\s+TABLE\s+(?:IF\s+EXISTS\s+)?`?([A-Za-z0-9_]+)`?'
            'CREATE\s+(?:UNIQUE\s+)?INDEX\s+[A-Za-z0-9_]+\s+ON\s+`?([A-Za-z0-9_]+)`?'
        )

        $found = @{}
        foreach ($p in $Paths) {
            # Strip -- comments so prose about a table is not mistaken for SQL.
            $sql = (Get-Content $p) -replace '--.*$', '' -join "`n"
            foreach ($pat in $patterns) {
                foreach ($m in [regex]::Matches($sql, $pat, 'IgnoreCase')) {
                    $name = $m.Groups[1].Value
                    if ($Existing.ContainsKey($name)) { $found[$name] = $true }
                }
            }
        }
        return @($found.Keys | Sort-Object)
    }

    function Record-Migration {
        param([string] $Name, [string] $Path, [string] $Mode, [int] $DurationMs = 0)
        Assert-SafeName $Name
        $sum  = Get-Checksum -Path $Path
        # not $host - that is a PowerShell automatic variable
        $user    = if ($env:USERNAME)     { $env:USERNAME }     else { 'unknown' }
        $machine = if ($env:COMPUTERNAME) { $env:COMPUTERNAME } else { 'unknown' }
        $who     = (("$user@$machine") -replace '[^A-Za-z0-9._@\-]', '')
        $sql  = "INSERT INTO schema_migrations (FILENAME, CHECKSUM, APPLIED_TS, APPLIED_BY, DURATION_MS, MODE) " +
                "VALUES ('$Name', '$sum', NOW(), '$who', $DurationMs, '$Mode') " +
                "ON DUPLICATE KEY UPDATE CHECKSUM=VALUES(CHECKSUM), APPLIED_TS=VALUES(APPLIED_TS), " +
                "APPLIED_BY=VALUES(APPLIED_BY), DURATION_MS=VALUES(DURATION_MS), MODE=VALUES(MODE);"
        Invoke-MysqlNonQuery -Cfg $cfg -Sql $sql
    }

    # ------------------------------------------------------------ the ordered list
    $orderFile = Join-Path $SqlDir 'migrations.order'
    $ordered = @()

    if (Test-Path $orderFile) {
        foreach ($raw in (Get-Content $orderFile)) {
            $line = $raw.Trim()
            if (-not $line -or $line.StartsWith('#')) { continue }
            $manual = $line.StartsWith('!')
            $name   = if ($manual) { $line.Substring(1).Trim() } else { $line }
            Assert-SafeName $name
            $ordered += [pscustomobject]@{ Name = $name; Manual = $manual }
        }
        Write-Ok "order from migrations.order ($($ordered.Count) entries)"
    } else {
        Write-Warn 'no migrations.order - falling back to filename order.'
        Write-Warn 'That is only safe if the names sort into dependency order (001_, 002_, ...).'
        foreach ($f in (Get-ChildItem $SqlDir -Filter '*.sql' -File | Sort-Object Name)) {
            Assert-SafeName $f.Name
            $ordered += [pscustomobject]@{ Name = $f.Name; Manual = $false }
        }
    }

    if ($ordered.Count -eq 0) { Fail "No migrations found in $SqlDir" }

    $missing = $ordered | Where-Object { -not (Test-Path (Join-Path $SqlDir $_.Name)) }
    if ($missing) { Fail ("Listed but not present in {0}:`n      {1}" -f $SqlDir, (($missing.Name) -join "`n      ")) }

    $applied = Get-AppliedMap

    # ------------------------------------------------------------ status
    $rows = foreach ($m in $ordered) {
        $path = Join-Path $SqlDir $m.Name
        $rec  = if ($applied.ContainsKey($m.Name)) { $applied[$m.Name] } else { $null }
        $state =
            if (-not $rec)                                      { if ($m.Manual) { 'PENDING (by hand)' } else { 'PENDING' } }
            elseif ((Get-Checksum -Path $path) -ne $rec.Checksum) { 'APPLIED (file changed!)' }
            else                                                 { "applied ($($rec.Mode))" }
        [pscustomobject]@{
            Migration = $m.Name
            State     = $state
            When      = if ($rec) { $rec.When } else { '' }
            Manual    = $m.Manual
            Path      = $path
            Applied   = [bool] $rec
            Changed   = ($rec -and (Get-Checksum -Path $path) -ne $rec.Checksum)
        }
    }

    if ($PSCmdlet.ParameterSetName -eq 'Status') {
        Write-Step "Status - $($cfg.Schema) on $($cfg.Name)"
        # -Width is not optional: with output redirected to a file or a pipe there
        # is no console width, and the table renders as blank lines.
        $rows | Format-Table Migration, State, When -AutoSize |
                Out-String -Width 200 | Write-Host

        $pending = @($rows | Where-Object { -not $_.Applied })
        $changed = @($rows | Where-Object { $_.Changed })
        $untracked = @(Get-ChildItem $SqlDir -Filter '*.sql' -File |
                       Where-Object { $ordered.Name -notcontains $_.Name } |
                       Select-Object -ExpandProperty Name)

        Write-Host "    pending: $($pending.Count)    applied: $($rows.Count - $pending.Count)"
        if ($changed.Count) {
            Write-Warn "$($changed.Count) applied migration(s) have changed on disk since they ran:"
            $changed | ForEach-Object { Write-Warn "   $($_.Migration)" }
            Write-Warn 'Editing an applied migration means the database and the repo disagree.'
        }
        if ($untracked.Count) {
            Write-Warn "$($untracked.Count) .sql file(s) in the folder are not in migrations.order:"
            $untracked | ForEach-Object { Write-Warn "   $_" }
        }
        exit 0
    }

    # ------------------------------------------------------------ adopt / mark
    if ($PSCmdlet.ParameterSetName -in @('Adopt','MarkApplied')) {
        $names = if ($Adopt) { $Adopt } else { $MarkApplied }
        $mode  = if ($Adopt) { 'adopted' } else { 'manual' }

        $heading = if ($Adopt) { 'Adopt - record as applied WITHOUT running' }
                   else        { 'Mark applied - record a migration you ran yourself' }
        Write-Step $heading

        foreach ($n in $names) {
            Assert-SafeName $n
            if (-not (Test-Path (Join-Path $SqlDir $n))) { Fail "Not found in ${SqlDir}: $n" }
            Write-Host "      $n"
        }

        if ($Adopt) {
            Write-Host ''
            Write-Warn 'These will be recorded as done WITHOUT being run.'
            Write-Warn 'Only adopt what the database demonstrably already has (check-migrations.sql).'
        }
        if ($DryRun) { Write-Host "`nDry run - nothing recorded." -ForegroundColor Green; exit 0 }

        Write-Host ''
        Confirm-Or-Exit -Word 'RECORD'

        foreach ($n in $names) {
            Record-Migration -Name $n -Path (Join-Path $SqlDir $n) -Mode $mode
            Write-Ok "recorded $n ($mode)"
        }
        exit 0
    }

    # ------------------------------------------------------------ up
    Write-Step 'Pending'

    $pending = @($rows | Where-Object { -not $_.Applied })
    $changed = @($rows | Where-Object { $_.Changed })

    if ($changed.Count -and -not $IgnoreChecksums) {
        $changed | ForEach-Object { Write-Warn "changed since it ran: $($_.Migration)" }
        Fail 'An applied migration has been edited. Review it, then re-run with -IgnoreChecksums if that was deliberate.'
    }

    if ($pending.Count -eq 0) {
        Write-Ok 'Nothing to do - every migration is applied.'
        exit 0
    }

    # Stop at the first pending manual migration; everything before it still runs.
    $firstManual = $pending | Where-Object { $_.Manual } | Select-Object -First 1
    $toRun = if ($firstManual) {
        $idx = [array]::IndexOf($pending.Migration, $firstManual.Migration)
        if ($idx -gt 0) { $pending[0..($idx - 1)] } else { @() }
    } else { $pending }

    $i = 0
    foreach ($r in $toRun) { $i++; Write-Host ("      {0,2}. {1}" -f $i, $r.Migration) }
    if (-not $toRun.Count) { Write-Host '      (none before the manual one)' }

    if ($firstManual) {
        Write-Host ''
        Write-Warn "then STOPS at: $($firstManual.Migration)  (must be run by a person)"
    }

    if ($toRun.Count -and -not $NoDump) {
        $existing = Get-SchemaTables -Cfg $cfg
        $affected = Get-AffectedTables -Paths ($toRun.Path) -Existing $existing
        Write-Host ''
        if ($affected.Count -eq 0) {
            Write-Host '    Backup: nothing - these only create new objects.'
        } else {
            Write-Host ("    Backup first, {0} existing table(s): {1}" -f $affected.Count, ($affected -join ', '))
        }
    }

    if ($DryRun) { Write-Host "`nDry run finished. Nothing was changed." -ForegroundColor Green; exit 0 }

    if ($toRun.Count) {
        Write-Host ''
        Confirm-Or-Exit -Word 'MIGRATE'

        if (-not $NoDump) {
            Write-Step 'Safety backup'
            $existing = Get-SchemaTables -Cfg $cfg
            $affected = Get-AffectedTables -Paths ($toRun.Path) -Existing $existing

            if ($affected.Count -eq 0) {
                Write-Ok 'these migrations only create new objects - nothing existing to back up.'
                Write-Skip 'the structure they add is reversed by the down-script at the foot of each file.'
            } else {
                New-DatabaseDump -Cfg $cfg -Label 'premigration' -Tables $affected | Out-Null
                Write-Skip 'only the tables these migrations touch - new tables and scratch tables are skipped.'
            }
        } else {
            Write-Warn 'backup skipped (-NoDump)'
        }

        Write-Step 'Applying'
        foreach ($r in $toRun) {
            Write-Host "    $($r.Migration) ... " -NoNewline
            $sw  = [System.Diagnostics.Stopwatch]::StartNew()
            $res = Invoke-MysqlFile -Cfg $cfg -Path $r.Path
            $sw.Stop()

            if ($res.Code -eq 0) {
                Write-Host 'applied' -ForegroundColor Green
                Record-Migration -Name $r.Migration -Path $r.Path -Mode 'run' -DurationMs ([int]$sw.ElapsedMilliseconds)
            }
            elseif ($res.Text -match "ERROR ($AlreadyAppliedCodes)") {
                Write-Host 'already in the database' -ForegroundColor DarkGray
                Write-Skip 'recording it as adopted so it is not tried again'
                Record-Migration -Name $r.Migration -Path $r.Path -Mode 'adopted'
            }
            else {
                Write-Host 'FAILED' -ForegroundColor Red
                Write-Host ''
                Write-Host $res.Text -ForegroundColor Red
                Fail @"
$($r.Migration) failed. It was NOT recorded, and nothing after it was run.

Either fix the cause and run -Up again (applied files are skipped), or restore
the dump taken a moment ago from $($cfg.BackupDir).

Do not run the remaining files by hand to catch up until you know why this failed.
"@
            }
        }
    }

    # ------------------------------------------------------------ handover
    if ($firstManual) {
        Write-Step 'Over to you'
        Write-Host "    $($firstManual.Migration) has to be run by a person." -ForegroundColor Yellow
        Write-Host '    Read the comments at the top of that file - it will say why.'
        Write-Host ''
        Write-Host '    When it is done, record it and carry on:' -ForegroundColor Yellow
        Write-Host "      .\migrate.ps1 -Config $Config -SqlDir $SqlDir -MarkApplied $($firstManual.Migration)"
        Write-Host "      .\migrate.ps1 -Config $Config -SqlDir $SqlDir -Up"
    } else {
        Write-Step 'Finished'
        Write-Host '    Everything in migrations.order is applied.'
        Write-Host "    Check any time with:  .\migrate.ps1 -Config $Config -SqlDir $SqlDir"
    }
}
catch {
    Write-Host "`nUNEXPECTED ERROR: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host $_.ScriptStackTrace
    exit 1
}
finally {
    Stop-Transcript | Out-Null
}
