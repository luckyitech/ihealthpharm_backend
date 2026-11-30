# git-deploy.ps1 - pull the deployment branch of both repos, build the backend with this PC's
# JDK 8, and stage a release folder for tomcat-deploy.ps1. Does NOT touch Tomcat or the database.
# Safe while staff are working (the build uses CPU for a few minutes - prefer a quiet moment).
#
#   powershell -ExecutionPolicy Bypass -File H:\Ihealthpharm\src\ihealthpharm_backend\deploy\git-deploy.ps1 -Check
#        shows what would come in from GitHub; changes nothing
#   powershell -ExecutionPolicy Bypass -File H:\Ihealthpharm\src\ihealthpharm_backend\deploy\git-deploy.ps1
#        git pull both repos, build the WAR, stage H:\Ihealthpharm\releases\<time>-be<sha>-fe<sha>
#
# Afterwards: migrate.ps1 -Up (if migrations are pending), then tomcat-deploy.ps1 at closing time.
# The frontend is NOT built here: the repo carries the built dist/ (no Node.js needed on this PC).

param([switch]$Check, [string]$Branch = 'deployment')
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'tomcat-common.ps1')
trap { Say ('ERROR ' + $_); Say 'Nothing in Tomcat or the database was changed.'; exit 1 }

$Be = Join-Path $SrcDir 'ihealthpharm_backend'
$Fe = Join-Path $SrcDir 'ihealthpharm_frontend'
$git = (Get-Command git -ErrorAction SilentlyContinue).Source
if (-not $git) { Stop-Here 'git is not installed or not on PATH (install Git for Windows).' }

function Invoke-Git($repo) {
    # PowerShell 5.1 turns anything a native program writes to stderr into an error record;
    # under 'Stop' a harmless git warning would abort. Judge git by its exit code instead.
    $ErrorActionPreference = 'Continue'
    $out = & $git -C $repo @args 2>&1 | ForEach-Object { "$_" }
    if ($LASTEXITCODE -ne 0) { Stop-Here "git $args failed in $repo : $out" }
    return $out
}

Say "=== GIT $(if ($Check) { 'CHECK' } else { 'PULL + BUILD' }) (branch $Branch) ==="
foreach ($repo in @($Be, $Fe)) {
    if (-not (Test-Path (Join-Path $repo '.git'))) { Stop-Here "not a git clone: $repo" }
    $name = Split-Path $repo -Leaf
    $cur = (Invoke-Git $repo rev-parse --abbrev-ref HEAD) | Select-Object -First 1
    if ($cur -ne $Branch) { Stop-Here "$name is on branch '$cur', expected '$Branch'." }
    $dirty = Invoke-Git $repo status --porcelain --untracked-files=no
    if ($dirty) { Stop-Here "$name has local edits - never edit files in the clone. Show this list to a developer:`n$dirty" }
    Invoke-Git $repo fetch --quiet origin | Out-Null
    $incoming = @(Invoke-Git $repo log --oneline "HEAD..origin/$Branch")
    if ($incoming.Count -eq 0 -or -not $incoming[0]) { Ok "$name : already up to date at $((Invoke-Git $repo rev-parse --short HEAD))" }
    else { Say "$name : $($incoming.Count) new commit(s) on GitHub:"; $incoming | ForEach-Object { Say "      $_" } }
}
if ($Check) { Say '=== CHECK ONLY - nothing was pulled or built. ==='; exit 0 }

foreach ($repo in @($Be, $Fe)) { Invoke-Git $repo pull --ff-only --quiet origin $Branch | Out-Null; Ok "$(Split-Path $repo -Leaf) now at $((Invoke-Git $repo log -1 --format='%h %s') | Select-Object -First 1)" }

# build the backend with this PC's JDK 8
$mvn = (Get-Command mvn.cmd -ErrorAction SilentlyContinue).Source
if (-not $mvn) { $mvn = Get-ChildItem 'H:\Ihealthpharm\tools' -Recurse -Filter 'mvn.cmd' -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty FullName }
if (-not $mvn) { Stop-Here 'Maven not found (mvn.cmd on PATH or under H:\Ihealthpharm\tools).' }
$env:JAVA_HOME = $JavaHome
$env:Path = (Join-Path $JavaHome 'bin') + ';' + $env:Path
$pom = Join-Path $Be 'backend\pom.xml'
$buildLog = Join-Path $LogDir ('maven-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.log')
Say "building the backend with JDK 8 (log: $buildLog) - a few minutes ..."
$ErrorActionPreference = 'Continue'
& $mvn -B -f $pom clean package *> $buildLog
$mvnExit = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
if ($mvnExit -ne 0) { Get-Content $buildLog -Tail 25 | ForEach-Object { Say "      $_" }; Stop-Here 'the Maven build failed (see above).' }
$tests = Select-String -Path $buildLog -Pattern 'Tests run: \d+, Failures: \d+, Errors: \d+, Skipped: \d+$' | Select-Object -Last 1
if ($tests) { Ok "build OK. $($tests.Line.Trim())" } else { Ok 'build OK.' }
$war = Join-Path $Be 'backend\target\Ihealthpharm-0.0.1-SNAPSHOT.war'
if (-not (Test-Path $war)) { Stop-Here "built WAR not found: $war" }
Add-Type -AssemblyName System.IO.Compression.FileSystem
$z = [IO.Compression.ZipFile]::OpenRead($war)
$leak = $z.Entries | Where-Object { $_.Name -eq 'application-local.properties' }
$z.Dispose()
if ($leak) { Stop-Here 'the WAR contains application-local.properties (developer secrets) - not staging it.' }

# stage the release
$feDist = Join-Path $Fe 'frontend\dist\angular'
$mainJs = Get-ChildItem $feDist -Filter 'main-es2015*.js' | Select-Object -First 1
if (-not $mainJs -or -not ([IO.File]::ReadAllText($mainJs.FullName).Contains('this.url="/ihealthpharmservice/"'))) {
    Stop-Here 'the frontend dist in the repo does not use the relative address /ihealthpharmservice/.'
}
$beSha = (Invoke-Git $Be rev-parse --short HEAD) | Select-Object -First 1
$feSha = (Invoke-Git $Fe rev-parse --short HEAD) | Select-Object -First 1
$rel = Join-Path $ReleasesDir ((Get-Date -Format 'yyyyMMdd-HHmm') + "-be$beSha-fe$feSha")
New-Item -ItemType Directory -Force (Join-Path $rel 'frontend') | Out-Null
Copy-Item $war $rel
Copy-Item (Join-Path $feDist '*') (Join-Path $rel 'frontend') -Recurse -Force
@(
  "staged    $(Get-Date -Format 'yyyy-MM-dd HH:mm') on $env:COMPUTERNAME",
  "backend   $((Invoke-Git $Be log -1 --format='%h %ad %s' --date=short) | Select-Object -First 1)",
  "frontend  $((Invoke-Git $Fe log -1 --format='%h %ad %s' --date=short) | Select-Object -First 1)",
  "built     with $JavaHome"
) | Set-Content (Join-Path $rel 'VERSION.txt')
Ok "release staged: $rel"
Say '=== NEXT: migrate.ps1 (status, then -Up if anything is pending), then tomcat-deploy.ps1 -Check, then at closing tomcat-deploy.ps1 ==='
