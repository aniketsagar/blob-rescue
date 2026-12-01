<#
  Sustained load on the real game (a com.jellypop.rust* test APK), driven over adb:
  fill the lab to its 16-jelly limit, then alternate dragging and resting until the
  time is up. Samples CPU limit, battery, thermal status, memory, process id and the
  frame timestamps SurfaceFlinger recorded for the game's surface.
  Changes one device setting (stay awake while charging) and restores it.
  adb input is not a hands-on playtest.
#>
param(
    [Parameter(Mandatory)][string]$Apk,
    [Parameter(Mandatory)][string]$OutDir,
    [double]$Minutes = 25,
    [int]$MinBatteryPct = 15,
    [double]$MaxBatteryC = 42,
    [string]$Serial = '<device-serial>',
    [string]$Adb = 'E:\Android\Sdk\platform-tools\adb.exe'
)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force $OutDir, "$OutDir\shots" | Out-Null
function Invoke-Adb { & $Adb -s $Serial @args }
function Get-Shell([string]$Command) { ((Invoke-Adb shell $Command 2>&1) -join "`n").Trim() }

if ((Get-Shell 'dumpsys window | grep isKeyguardShowing') -notmatch 'isKeyguardShowing=false') { throw 'The phone is locked.' }
$aapt = (Get-ChildItem 'E:\Android\Sdk\build-tools\*\aapt2.exe' | Select-Object -Last 1).FullName
$package = (& $aapt dump badging $Apk | Select-String "^package: name='([^']+)'" | Select-Object -First 1).Matches[0].Groups[1].Value
if ($package -notlike 'com.jellypop.rustgame.*') { throw "refusing unexpected package $package" }
"apk: $Apk`npackage: $package`nsha256: $((Get-FileHash $Apk).Hash)`nstarted: $(Get-Date -f o)`nminutes: $Minutes" | Set-Content "$OutDir\run.txt"

$samples = "$OutDir\samples.csv"
$script:layer = $null
function Get-Frames {
    # Presented-frame timestamps of the game's surface (last 127 frames at most).
    if (-not $script:layer) { return $null }
    $rows = (Get-Shell "dumpsys SurfaceFlinger --latency '$script:layer'") -split "`n" | Select-Object -Skip 1
    $t = foreach ($row in $rows) {
        $p = $row.Trim() -split '\s+'
        if ($p.Count -eq 3) { $v = [long]$p[1]; if ($v -gt 0 -and $v -lt [long]::MaxValue) { $v } }
    }
    $t = @($t)
    if ($t.Count -lt 2) { return $null }
    $gaps = for ($i = 1; $i -lt $t.Count; $i++) { ($t[$i] - $t[$i - 1]) / 1e6 }
    $sorted = @($gaps | Sort-Object)
    [pscustomobject]@{
        frames = $t.Count
        fps    = [math]::Round(($t.Count - 1) / (($t[-1] - $t[0]) / 1e9), 1)
        p50    = [math]::Round($sorted[[int](($sorted.Count - 1) * 0.5)], 1)
        p95    = [math]::Round($sorted[[int](($sorted.Count - 1) * 0.95)], 1)
        max    = [math]::Round($sorted[-1], 1)
    }
}
function Add-Sample([string]$Phase) {
    $battery = Get-Shell 'dumpsys battery'
    $field = { param($name) if ($battery -match "(?m)^\s*${name}: (\S+)") { $Matches[1] } }
    $cpu = '/sys/devices/system/cpu/cpufreq'
    $f = Get-Frames
    $row = [pscustomobject]@{
        time        = (Get-Date).ToString('o')
        elapsed_s   = [int]$clock.Elapsed.TotalSeconds
        phase       = $Phase
        pid         = Get-Shell "pidof $package"
        max4        = Get-Shell "cat $cpu/policy4/scaling_max_freq 2>/dev/null"
        max7        = Get-Shell "cat $cpu/policy7/scaling_max_freq 2>/dev/null"
        cur         = (Get-Shell "cat $cpu/policy*/scaling_cur_freq 2>/dev/null") -replace "`n", ' '
        battery_pct = & $field 'level'
        battery_c10 = & $field 'temperature'
        current_now = & $field 'current now'
        thermal     = if ((Get-Shell 'dumpsys thermalservice') -match 'Thermal Status: (\d+)') { $Matches[1] }
        focused     = [bool]((Get-Shell 'dumpsys window | grep mCurrentFocus') -match [regex]::Escape($package))
        frames      = $f.frames; fps = $f.fps; gap_p50_ms = $f.p50; gap_p95_ms = $f.p95; gap_max_ms = $f.max
    }
    $row | Export-Csv $samples -Append -NoTypeInformation
    $row
}
function Save-Memory {
    "== $(Get-Date -f o) elapsed $([int]$clock.Elapsed.TotalSeconds) s" | Add-Content "$OutDir\meminfo.txt"
    Get-Shell "dumpsys meminfo $package" | Add-Content "$OutDir\meminfo.txt"
}
function Save-Shot([string]$Name) {
    Get-Shell 'screencap -p /data/local/tmp/jp-shot.png' | Out-Null
    Invoke-Adb pull /data/local/tmp/jp-shot.png "$OutDir\shots\$Name.png" | Out-Null
    Get-Shell 'rm -f /data/local/tmp/jp-shot.png' | Out-Null
}

$stayAwake = Get-Shell 'settings get global stay_on_while_plugged_in'
Invoke-Adb install -r $Apk
if ($LASTEXITCODE) { throw 'install failed' }
$logcat = Start-Process $Adb -ArgumentList '-s', $Serial, 'logcat', '-v', 'time', '-T', '1' -RedirectStandardOutput "$OutDir\logcat.txt" -PassThru -NoNewWindow
$clock = [Diagnostics.Stopwatch]::StartNew()
$stop = 'time reached'
try {
    Get-Shell 'settings put global stay_on_while_plugged_in 7' | Out-Null
    Get-Shell 'input keyevent KEYCODE_WAKEUP' | Out-Null
    Get-Shell "am force-stop $package" | Out-Null
    $activity = (Get-Shell "cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER $package") -split "`n" | Select-Object -Last 1
    if ($activity -notlike "$package/*") { throw 'no launcher activity' }
    Get-Shell "am start -n $activity" | Out-Null
    Start-Sleep -Seconds 8
    $script:layer = (Get-Shell 'dumpsys SurfaceFlinger --list') -split "`n" |
        Where-Object { $_ -match [regex]::Escape($package) -and $_ -match 'SurfaceView' -and $_ -notmatch 'Background' } |
        Select-Object -Last 1
    "surface layer: $script:layer" | Add-Content "$OutDir\run.txt"
    Add-Sample 'start' | Out-Null; Save-Memory; Save-Shot '00_start'
    # Space spawns one jelly; spawning is refused when there is no room or at 16.
    foreach ($i in 1..30) { Get-Shell 'input keyevent KEYCODE_SPACE' | Out-Null; Start-Sleep -Milliseconds 900 }
    Start-Sleep -Seconds 5
    Add-Sample 'filled' | Out-Null; Save-Memory; Save-Shot '01_filled'

    # Screen pixels (1080x2400): drags start inside the pile and pull upwards or across.
    $drags = @(
        '300 1950 800 900', '780 1950 250 1000', '540 1900 540 700', '200 1850 900 1850',
        '850 1750 200 1500', '450 2000 700 800', '650 1800 150 900', '540 2050 950 1100')
    $cycle = 0
    while ($clock.Elapsed.TotalMinutes -lt $Minutes) {
        $cycle++
        # About 40 s of dragging, then about 20 s at rest.
        $until = $clock.Elapsed.TotalSeconds + 40
        $d = 0
        while ($clock.Elapsed.TotalSeconds -lt $until) {
            $swipe = Start-Process $Adb -ArgumentList (@('-s', $Serial, 'shell', 'input', 'swipe') + ($drags[($cycle + $d) % $drags.Count] -split ' ') + '4000') -PassThru -NoNewWindow
            Start-Sleep -Milliseconds 2000
            $s = Add-Sample 'drag'
            $swipe.WaitForExit()
            $d++
        }
        Start-Sleep -Seconds 14
        $s = Add-Sample 'rest'
        if (($cycle % 2) -eq 1) { Save-Memory; Save-Shot ('c{0:d2}' -f $cycle) }
        # Keep the pile full: a hard fling can leave room after a reset or recovery.
        Get-Shell 'input keyevent KEYCODE_SPACE' | Out-Null
        if (-not $s.pid) { $stop = 'process disappeared'; break }
        if (-not $s.focused) { $stop = 'game lost focus'; break }
        if ($s.battery_pct -and [int]$s.battery_pct -lt $MinBatteryPct) { $stop = "battery below $MinBatteryPct %"; break }
        if ($s.battery_c10 -and [int]$s.battery_c10 -gt $MaxBatteryC * 10) { $stop = "battery above $MaxBatteryC C"; break }
        if ([int]$s.thermal -ge 3) { $stop = "thermal status $($s.thermal)"; break }
    }
    Add-Sample 'end' | Out-Null; Save-Memory; Save-Shot '99_end'
}
finally {
    "stopped: $stop at $(Get-Date -f o), elapsed $([int]$clock.Elapsed.TotalSeconds) s" | Add-Content "$OutDir\run.txt"
    Stop-Process -Id $logcat.Id -Force -Confirm:$false -ErrorAction SilentlyContinue
    if ($stayAwake -match '^\d+$') { Get-Shell "settings put global stay_on_while_plugged_in $stayAwake" | Out-Null }
    else { Get-Shell 'settings delete global stay_on_while_plugged_in' | Out-Null }
    Get-Shell "am force-stop $package" | Out-Null
}
Select-String -Path "$OutDir\logcat.txt" -Pattern 'limitCPUFreq|FATAL EXCEPTION|Fatal signal|SCRIPT ERROR|E/godot|ANR in|lowmemorykiller.*jellypop' |
    ForEach-Object Line | Set-Content "$OutDir\system_events.txt"
Get-Content "$OutDir\run.txt"
