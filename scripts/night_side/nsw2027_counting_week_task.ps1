<#
.SYNOPSIS
  Twice-daily counting-week runner for NSW 2027 (10:00 AM and 5:00 PM Sydney time).

.DESCRIPTION
  Runs from Sunday 14 March 2027 (day after Saturday 13 March 2027 NSW polling day)
  until return of writs. Invokes scripts/night_side/publish_nsw2027_bundle.py with
  --status auto so:
    - Counting week stays on `night.status = "counting_week"` (no red PAUSED banner)
    - Automatically flips to `night.status = "final"` (`final = true`) and retires
      speculative `final-three` once all 93/93 Legislative Assembly seats declare
    - Aborts with zero R2 uploads if any builder stage or pre-upload integrity check fails
    - Stops cleanly (no-op) before 2027-03-14 or once both LA & LC are declared final.
#>
[CmdletBinding()]
param(
    [string]$SnapshotDir = "C:\night27\feed",
    [string]$StagingDir = "C:\night27\stage",
    [string]$StagesJson = "C:\night27\stages.json",
    [string]$LogFile = "C:\night27\counting-week.log",
    [string]$StartDate = "2027-03-14",
    [switch]$DryRun,
    [switch]$Force
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$Publisher = Join-Path $RepoRoot "scripts\night_side\publish_nsw2027_bundle.py"

$LogDir = Split-Path -Parent $LogFile
if ($LogDir -and -not (Test-Path $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }

function Write-Log([string]$Msg) {
    $line = "[{0}] {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Msg
    Add-Content -Path $LogFile -Value $line -Encoding UTF8
    Write-Output $line
}

# 1. Pre-election guard (safe to register months before 13 March 2027)
$today = (Get-Date).Date
$start = [datetime]::ParseExact($StartDate, "yyyy-MM-dd", $null)
if (-not $Force -and $today -lt $start) {
    Write-Log "SKIP: pre-election ($($today.ToString('yyyy-MM-dd')) < $StartDate). Pass -Force to override."
    exit 0
}

# 2. Completion guard (stop re-publishing once LA final and optional LC final)
$nightJson = Join-Path $StagingDir "nsw2027.json"
$nightMirrored = Join-Path $StagingDir "auspol\night\nsw2027.json"
$existingNight = if (Test-Path $nightMirrored) { $nightMirrored } elseif (Test-Path $nightJson) { $nightJson } else { $null }
if (-not $Force -and $existingNight) {
    try {
        $doc = Get-Content -Raw -Path $existingNight | ConvertFrom-Json
        $laFinal = ($doc.night -and ($doc.night.final -eq $true -or $doc.night.status -eq "final"))
        $uhPath = Join-Path (Split-Path -Parent $existingNight) "raw-upper-house-nsw2027.json"
        $lcDone = $true
        if (Test-Path $uhPath) {
            $uhDoc = Get-Content -Raw -Path $uhPath | ConvertFrom-Json
            $lcDone = ($uhDoc.final -eq $true)
        }
        if ($laFinal -and $lcDone) {
            Write-Log "DONE: nsw2027 LA + LC already declared final at $existingNight; skipping publish."
            exit 0
        }
    } catch {
        Write-Log "WARN: could not inspect existing night JSON ($($_.Exception.Message)); continuing."
    }
}

# 3. Run single fail-fast bundle publisher
$pyArgs = @(
    $Publisher,
    "--election", "nsw2027",
    "--snapshot-dir", $SnapshotDir,
    "--staging-dir", $StagingDir,
    "--status", "auto",
    "--expected-seats", "93"
)
if (Test-Path $StagesJson) {
    $pyArgs += @("--stages-json", $StagesJson)
}
if ($DryRun) {
    $pyArgs += "--dry-run"
} else {
    $pyArgs += @("--upload", "--verify-live")
}

Write-Log "START: python $($pyArgs -join ' ')"
$output = & python @pyArgs 2>&1
$rc = $LASTEXITCODE
foreach ($l in $output) { Write-Log "  $l" }
Write-Log "END: rc=$rc"
exit $rc
