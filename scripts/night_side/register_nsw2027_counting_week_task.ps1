<#
.SYNOPSIS
  Registers the twice-daily Windows Scheduled Task for NSW 2027 counting week.

.DESCRIPTION
  Creates task `Auspol-NSW2027-CountingWeek` triggering daily at 10:00 AM and 5:00 PM
  starting Sunday 14 March 2027 (the day after NSW's 13 March 2027 election).
  Safe to register immediately: the runner no-ops before 2027-03-14 and stops once
  all 93 LA seats + 21 LC seats are declared final.
#>
[CmdletBinding()]
param(
    [string]$TaskName = "Auspol-NSW2027-CountingWeek",
    [string]$StartDate = "2027-03-14"
)

$ErrorActionPreference = "Stop"
$Runner = (Resolve-Path (Join-Path $PSScriptRoot "nsw2027_counting_week_task.ps1")).Path
$argLine = "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$Runner`""

$action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument $argLine -WorkingDirectory (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$t1 = New-ScheduledTaskTrigger -Daily -At ([datetime]::ParseExact("$StartDate 10:00", "yyyy-MM-dd HH:mm", $null))
$t2 = New-ScheduledTaskTrigger -Daily -At ([datetime]::ParseExact("$StartDate 17:00", "yyyy-MM-dd HH:mm", $null))
$settings = New-ScheduledTaskSettingsSet `
    -StartWhenAvailable `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit (New-TimeSpan -Minutes 20) `
    -MultipleInstances IgnoreNew

Register-ScheduledTask `
    -TaskName $TaskName `
    -Action $action `
    -Trigger @($t1, $t2) `
    -Settings $settings `
    -Description "Twice-daily (10am & 5pm) fail-fast NSW 2027 counting-week bundle publisher (starts Sun 14 Mar 2027, auto-flips to final at 93/93 LA seats)." `
    -Force | Out-Null

$info = Get-ScheduledTask -TaskName $TaskName
$triggers = ($info.Triggers | ForEach-Object { $_.StartBoundary }) -join ", "
Write-Output ("REGISTERED: {0} | State={1} | Triggers={2}" -f $info.TaskName, $info.State, $triggers)
