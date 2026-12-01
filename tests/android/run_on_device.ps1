<#
.SYNOPSIS
  Runs the Android physics measurements on a connected phone and keeps the raw logs.
.DESCRIPTION
  -Mode native  pushes the standalone ARM64 binaries to /data/local/tmp (no app):
                parity replay of desktop reference traces, benchmark, optional soak.
  -Mode app     installs a benchmark APK from export_apk.ps1, starts it and records
                its log plus, every few seconds, the CPU frequency limit and current
                frequency, battery, charging state, thermal status and memory.

  The phone must be unlocked and left alone. While it runs, "stay awake while
  charging" is switched on and put back afterwards. The log is read from the moment of
  the start; it is not cleared.
.EXAMPLE
  pwsh tests/android/run_on_device.ps1 -Mode native -Traces C:\temp\parity -OutDir C:\temp\jp-run1
  pwsh tests/android/run_on_device.ps1 -Mode app -Apk C:\temp\jp-bench\apk\jellypop-benchmark-release.apk -OutDir C:\temp\jp-run2
#>
param(
    [Parameter(Mandatory)][ValidateSet('native', 'app')][string]$Mode,
    [Parameter(Mandatory)][string]$OutDir,
    [string]$Serial,
    [string]$Apk,
    # native mode: directory of traces from tests/parity (quick set: about 120 MB).
    [string]$Traces,
    [int]$SoakSeconds = 0,
    # app mode: give up after this many minutes.
    [int]$TimeoutMinutes = 40,
    [string]$Ndk = $(if ($env:ANDROID_NDK_HOME) { $env:ANDROID_NDK_HOME } else { 'E:\Android\Sdk\ndk\29.0.14206865' }),
    [string]$Adb = 'E:\Android\Sdk\platform-tools\adb.exe'
)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
New-Item -ItemType Directory -Force $OutDir | Out-Null

$devices = @(& $Adb devices | Select-String '^(\S+)\s+device$' | ForEach-Object { $_.Matches[0].Groups[1].Value })
if (-not $Serial) {
    if ($devices.Count -ne 1) { throw "Connect exactly one authorised device or pass -Serial (found $($devices.Count))." }
    $Serial = $devices[0]
}
function Invoke-Adb { & $Adb -s $Serial @args }
function Get-Shell([string]$Command) { ((Invoke-Adb shell $Command 2>&1) -join "`n").Trim() }

# Behind a lock screen the app is not shown and the screen switches off mid-run.
if ((Get-Shell 'dumpsys window | grep isKeyguardShowing') -notmatch 'isKeyguardShowing=false') {
    throw 'The phone is locked (or its lock state cannot be read). Unlock it and run again.'
}
$stayAwake = Get-Shell 'settings get global stay_on_while_plugged_in'
function Restore-StayAwake {
    if ($stayAwake -match '^\d+$') { Get-Shell "settings put global stay_on_while_plugged_in $stayAwake" | Out-Null }
    else { Get-Shell 'settings delete global stay_on_while_plugged_in' | Out-Null }
}

$cpu = '/sys/devices/system/cpu/cpufreq'
function Get-Sample {
    $battery = Get-Shell 'dumpsys battery'
    $field = { param($name) if ($battery -match "(?m)^\s*${name}: (\S+)") { $Matches[1] } }
    [pscustomobject]@{
        time        = (Get-Date).ToString('o')
        max0        = Get-Shell "cat $cpu/policy0/scaling_max_freq 2>/dev/null"
        max4        = Get-Shell "cat $cpu/policy4/scaling_max_freq 2>/dev/null"
        max7        = Get-Shell "cat $cpu/policy7/scaling_max_freq 2>/dev/null"
        cur         = (Get-Shell "cat $cpu/policy*/scaling_cur_freq 2>/dev/null") -replace "`n", ' '
        battery_pct = & $field 'level'
        battery_c10 = & $field 'temperature'
        battery_status = & $field 'status'
        usb_power   = & $field 'USB powered'
        ac_power    = & $field 'AC powered'
        thermal     = if ((Get-Shell 'dumpsys thermalservice') -match 'Thermal Status: (\d+)') { $Matches[1] }
    }
}

@(
    "date: $((Get-Date).ToString('o'))"
    "model: $(Get-Shell 'getprop ro.product.model')   soc: $(Get-Shell 'getprop ro.soc.model')"
    "android: $(Get-Shell 'getprop ro.build.version.release') (API $(Get-Shell 'getprop ro.build.version.sdk'))"
    "abi: $(Get-Shell 'getprop ro.product.cpu.abi')   page size: $(Get-Shell 'getconf PAGE_SIZE')"
    "low_power: $(Get-Shell 'settings get global low_power')"
    "commit: $(git -C $repo rev-parse HEAD)  uncommitted: $(@(git -C $repo status --porcelain).Count) paths"
) | Tee-Object (Join-Path $OutDir 'device.txt')
$samples = Join-Path $OutDir 'samples.csv'
Get-Sample | Export-Csv $samples -NoTypeInformation

if ($Mode -eq 'native') {
    $toolchain = Join-Path $Ndk 'toolchains\llvm\prebuilt\windows-x86_64\bin'
    $env:CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER = Join-Path $toolchain 'aarch64-linux-android24-clang.cmd'
    $env:CARGO_TARGET_AARCH64_LINUX_ANDROID_RUSTFLAGS = '-C link-arg=-Wl,-z,max-page-size=16384'
    cargo build --release --target aarch64-linux-android --manifest-path (Join-Path $repo 'rust\Cargo.toml') -p jelly_physics_bench --bins
    if ($LASTEXITCODE) { throw 'cargo build failed' }
    $remote = '/data/local/tmp/jellypop'
    # The folder is deleted afterwards, so it must not hold anything from before.
    if (Get-Shell "ls -d $remote 2>/dev/null") { throw "$remote already exists on the phone; inspect and remove it first." }
    Get-Shell "mkdir -p $remote/traces" | Out-Null
    try {
        Get-Shell 'settings put global stay_on_while_plugged_in 7' | Out-Null
        Get-Shell 'input keyevent KEYCODE_WAKEUP' | Out-Null
        foreach ($name in 'jelly_physics_bench', 'parity') {
            Invoke-Adb push (Join-Path $repo "rust\target\aarch64-linux-android\release\$name") "$remote/$name" | Out-Null
            Get-Shell "chmod 755 $remote/$name" | Out-Null
        }
        if ($Traces) {
            Get-ChildItem $Traces -File | Where-Object Extension -in '.trace', '.phase' | ForEach-Object {
                Invoke-Adb push $_.FullName "$remote/traces/$($_.Name)" | Out-Null
            }
            Invoke-Adb shell "$remote/parity $remote/traces; echo parity exit `$?" | Tee-Object (Join-Path $OutDir 'parity_arm64.txt')
            Get-Sample | Export-Csv $samples -Append -NoTypeInformation
        }
        Invoke-Adb shell "$remote/jelly_physics_bench --phases --repeat 3; echo bench exit `$?" | Tee-Object (Join-Path $OutDir 'bench_arm64.txt')
        Get-Sample | Export-Csv $samples -Append -NoTypeInformation
        if ($SoakSeconds -gt 0) {
            $job = Start-Job -ArgumentList $Adb, $Serial, "$remote/jelly_physics_bench --soak $SoakSeconds --jellies 16; echo soak exit `$?", (Join-Path $OutDir 'soak_arm64.txt') {
                param($adb, $serial, $command, $file) & $adb -s $serial shell $command | Set-Content $file }
            while ($job.State -eq 'Running') { Start-Sleep -Seconds 10; Get-Sample | Export-Csv $samples -Append -NoTypeInformation }
            Receive-Job $job -Wait -AutoRemoveJob
        }
    }
    finally {
        Get-Shell "rm -rf /data/local/tmp/jellypop" | Out-Null
        Restore-StayAwake
    }
}
else {
    if (-not $Apk -or -not (Test-Path $Apk)) { throw 'app mode needs -Apk <file>.' }
    $aapt = (Get-ChildItem 'E:\Android\Sdk\build-tools\*\aapt2.exe' | Select-Object -Last 1).FullName
    $match = & $aapt dump badging $Apk | Select-String "^package: name='([^']+)'" | Select-Object -First 1
    $package = if ($match) { $match.Matches[0].Groups[1].Value }
    if (-not $package) { throw 'cannot read the package name from the APK' }
    if ($package -notlike 'com.jellypop.rust*') { throw "refusing to install unexpected package $package" }
    "apk: $Apk`npackage: $package`nsha256: $((Get-FileHash $Apk).Hash)" | Tee-Object (Join-Path $OutDir 'device.txt') -Append
    Invoke-Adb install -r $Apk
    if ($LASTEXITCODE) { throw 'install failed' }
    $logFile = Join-Path $OutDir 'logcat.txt'
    $logcat = Start-Process $Adb -ArgumentList '-s', $Serial, 'logcat', '-v', 'time', '-T', '1' -RedirectStandardOutput $logFile -PassThru -NoNewWindow
    try {
        Get-Shell 'settings put global stay_on_while_plugged_in 7' | Out-Null
        Get-Shell 'input keyevent KEYCODE_WAKEUP' | Out-Null
        Get-Shell "am force-stop $package" | Out-Null
        # Not `monkey`: it can unfreeze screen rotation, a setting change.
        $activity = (Get-Shell "cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER $package") -split "`n" | Select-Object -Last 1
        if ($activity -notlike "$package/*") { throw "no launcher activity found for $package" }
        $started = Get-Shell "am start -n $activity"
        if ($started -match '(?m)^Error') { throw "launch failed: $started" }
        $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
        $done = $false; $tick = 0
        while (-not $done -and (Get-Date) -lt $deadline) {
            Start-Sleep -Seconds 5
            Get-Sample | Export-Csv $samples -Append -NoTypeInformation
            if (($tick++ % 12) -eq 0) {
                "== $((Get-Date).ToString('o'))" | Add-Content (Join-Path $OutDir 'meminfo.txt')
                Get-Shell "dumpsys meminfo $package" | Add-Content (Join-Path $OutDir 'meminfo.txt')
                "$((Get-Date).ToString('o')) $(Get-Shell 'dumpsys window | grep mCurrentFocus')" | Add-Content (Join-Path $OutDir 'focus.txt')
            }
            $done = [bool](Select-String -Path $logFile -Pattern 'JB\|(done|error)\|' -Quiet)
        }
        Get-Shell 'screencap -p /data/local/tmp/jellypop-end.png' | Out-Null
        Invoke-Adb pull /data/local/tmp/jellypop-end.png (Join-Path $OutDir 'end.png') | Out-Null
        Get-Shell 'rm -f /data/local/tmp/jellypop-end.png' | Out-Null
        if (-not $done) { Write-Warning "No JB|done line within $TimeoutMinutes minutes." }
    }
    finally {
        Stop-Process -Id $logcat.Id -Force -Confirm:$false -ErrorAction SilentlyContinue
        Restore-StayAwake
        Get-Shell "am force-stop $package" | Out-Null
    }
    Select-String -Path $logFile -Pattern 'JB\|' | ForEach-Object { $_.Line -replace '^.*?(JB\|)', '$1' } | Set-Content (Join-Path $OutDir 'results.txt')
    Select-String -Path $logFile -Pattern 'limitCPUFreq|FATAL EXCEPTION|Fatal signal|SCRIPT ERROR|E/godot' | Set-Content (Join-Path $OutDir 'system_events.txt')
    "results: $(@(Get-Content (Join-Path $OutDir 'results.txt')).Count) lines; installed package left on the device: $package"
}
Get-Sample | Export-Csv $samples -Append -NoTypeInformation
"raw output in $OutDir"
