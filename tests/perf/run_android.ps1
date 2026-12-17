<#
.SYNOPSIS
  Runs the performance scene (blob_perf.tscn) on a connected Android phone for one or
  more APKs and saves the PERF lines and a memory reading for each.
.DESCRIPTION
  The APKs come from tests/android/export_apk.ps1 -MainScene res://tests/perf/blob_perf.tscn
  (package com.jellypop.blobrescue.perf.release). The package is removed afterwards.
  Keep the phone unlocked, unplugged from fast charging if possible, and cool.
.EXAMPLE
  pwsh tests/perf/run_android.ps1 -OutDir <folder> -Runs @{before='a.apk'; after='b.apk'}
#>
param(
    [Parameter(Mandatory)][hashtable]$Runs,
    [Parameter(Mandatory)][string]$OutDir,
    [string]$Adb = 'E:\Android\Sdk\platform-tools\adb.exe',
    [string]$Package = 'com.jellypop.blobrescue.perf.release'
)
$ErrorActionPreference = 'Stop'
if (@(& $Adb devices | Select-String "`tdevice$").Count -ne 1) { throw 'Connect exactly one phone with USB debugging allowed (adb devices).' }
New-Item -ItemType Directory -Force $OutDir | Out-Null
# "before" sorts after "after": run in reverse name order, so before runs first.
foreach ($name in ($Runs.Keys | Sort-Object -Descending)) {
    & $Adb install -r $Runs[$name] | Out-Null
    if ($LASTEXITCODE) { throw "install failed: $($Runs[$name])" }
    & $Adb logcat -c
    & $Adb shell input keyevent KEYCODE_WAKEUP
    & $Adb shell monkey -p $Package -c android.intent.category.LAUNCHER 1 | Out-Null
    Start-Sleep -Seconds 30
    & $Adb shell dumpsys meminfo $Package | Set-Content (Join-Path $OutDir "meminfo_$name.txt")
    $deadline = (Get-Date).AddMinutes(4)
    do {
        Start-Sleep -Seconds 5
        $log = & $Adb logcat -d -s godot:*
    } until (($log -match 'PERF done') -or (Get-Date) -gt $deadline)
    $log | Set-Content (Join-Path $OutDir "perf_android_$name.txt")
    if (-not ($log -match 'PERF done')) { Write-Warning "$name did not finish (see the log)" }
    & $Adb shell am force-stop $Package
    "== $name"
    $log | Select-String 'PERF (device|phase=\S+ (metric=(frame|tick|event|render_cpu|render_gpu)|memory))' | ForEach-Object { $_.Line -replace '^.*?PERF', 'PERF' }
    Start-Sleep -Seconds 30 # let the phone cool between runs
}
& $Adb uninstall $Package | Out-Null
