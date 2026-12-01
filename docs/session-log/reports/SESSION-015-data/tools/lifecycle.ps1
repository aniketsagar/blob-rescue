<#
  Scripted interaction and lifecycle checks on a com.jellypop.rustgame.* test APK:
  on-screen buttons, a drag, home/relaunch, notification shade, recent apps, a long
  stay in the background, a background process kill and the back key. Screenshots are
  taken only while the game is in front. Screen lock is NOT covered (it needs the
  owner to unlock the phone). adb input is not a hands-on playtest.
#>
param(
    [Parameter(Mandatory)][string]$Apk,
    [Parameter(Mandatory)][string]$OutDir,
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

$steps = "$OutDir\steps.txt"
"apk: $Apk`nsha256: $((Get-FileHash $Apk).Hash)`nstarted: $(Get-Date -f o)" | Set-Content $steps
function Step([string]$Name) {
    $appPid = Get-Shell "pidof $package"
    $focus = if ((Get-Shell 'dumpsys window | grep mCurrentFocus') -match [regex]::Escape($package)) { 'game' } else { 'other' }
    "$(Get-Date -f HH:mm:ss)  $($Name.PadRight(34)) pid=$appPid focus=$focus" | Tee-Object $steps -Append
}
function Shot([string]$Name) {
    if ((Get-Shell 'dumpsys window | grep mCurrentFocus') -notmatch [regex]::Escape($package)) {
        "  screenshot $Name skipped: game not in front" | Tee-Object $steps -Append; return
    }
    Get-Shell 'screencap -p /data/local/tmp/jp-shot.png' | Out-Null
    Invoke-Adb pull /data/local/tmp/jp-shot.png "$OutDir\shots\$Name.png" | Out-Null
    Get-Shell 'rm -f /data/local/tmp/jp-shot.png' | Out-Null
}
function Tap($x, $y, $wait = 1.5) { Get-Shell "input tap $x $y" | Out-Null; Start-Sleep -Seconds $wait }
# Button centres in screen pixels (1080x2400, portrait, immersive).
$physics = 124, 302; $spawn = 332, 302; $reset = 538, 302; $debug = 742, 302; $pause = 946, 302

Invoke-Adb install -r $Apk | Out-Null
if ($LASTEXITCODE) { throw 'install failed' }
$logcat = Start-Process $Adb -ArgumentList '-s', $Serial, 'logcat', '-v', 'time', '-T', '1' -RedirectStandardOutput "$OutDir\logcat.txt" -PassThru -NoNewWindow
try {
    Get-Shell "am force-stop $package" | Out-Null
    $activity = (Get-Shell "cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER $package") -split "`n" | Select-Object -Last 1
    if ($activity -notlike "$package/*") { throw 'no launcher activity' }
    function Launch { Get-Shell "am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -n $activity" | Out-Null }

    Launch; Start-Sleep 8; Step 'cold start'; Shot '01_start'
    foreach ($i in 1..5) { Tap $spawn[0] $spawn[1] 1 }; Start-Sleep 4; Step 'Spawn button x5'; Shot '02_spawned'
    Tap $pause[0] $pause[1]; Step 'Pause button'; Shot '03_paused'
    Start-Sleep 3; Shot '04_paused_3s_later'
    Tap $pause[0] $pause[1]; Step 'Pause button again (resume)'; Shot '05_resumed'
    Tap $debug[0] $debug[1]; Step 'Debug button on'; Shot '06_debug_on'
    Tap $debug[0] $debug[1]; Step 'Debug button off'; Shot '07_debug_off'
    Tap $physics[0] $physics[1]; Step 'Physics panel open'; Shot '08_panel_open'
    Tap $physics[0] $physics[1]; Step 'Physics panel closed'; Shot '09_panel_closed'
    $drag = Start-Process $Adb -ArgumentList '-s', $Serial, 'shell', 'input', 'swipe', '540', '1880', '540', '900', '5000' -PassThru -NoNewWindow
    Start-Sleep -Seconds 4; Shot '10_mid_drag'; $drag.WaitForExit(); Step 'drag and release'
    Start-Sleep 5; Shot '11_after_drag'
    Tap $reset[0] $reset[1] 3; Step 'Reset button'; Shot '12_reset'
    foreach ($i in 1..7) { Tap $spawn[0] $spawn[1] 1 }; Start-Sleep 6; Shot '13_before_background'

    Get-Shell 'input keyevent KEYCODE_HOME' | Out-Null; Start-Sleep 10; Step 'home, 10 s'
    Launch; Start-Sleep 3; Step 'relaunch'; Shot '14_after_home'
    Get-Shell 'cmd statusbar expand-notifications' | Out-Null; Start-Sleep 4; Step 'notification shade open'
    Get-Shell 'cmd statusbar collapse' | Out-Null; Start-Sleep 3; Step 'notification shade closed'; Shot '15_after_shade'
    Get-Shell 'input keyevent KEYCODE_APP_SWITCH' | Out-Null; Start-Sleep 4; Step 'recent apps'
    Launch; Start-Sleep 3; Step 'return from recent apps'; Shot '16_after_recents'
    Get-Shell 'input keyevent KEYCODE_HOME' | Out-Null; Start-Sleep 90; Step 'home, 90 s'
    Launch; Start-Sleep 3; Step 'relaunch after 90 s'; Shot '17_after_90s'
    foreach ($i in 1..5) {
        Get-Shell 'input keyevent KEYCODE_HOME' | Out-Null; Start-Sleep 2
        Launch; Start-Sleep 2; Step "rapid background cycle $i"
    }
    Shot '18_after_cycles'
    Tap $spawn[0] $spawn[1] 4; Step 'spawn after resume'; Shot '19_spawn_after_resume'
    $drag = Start-Process $Adb -ArgumentList '-s', $Serial, 'shell', 'input', 'swipe', '540', '1880', '900', '1100', '2000' -PassThru -NoNewWindow
    $drag.WaitForExit(); Start-Sleep 5; Step 'drag after resume'; Shot '20_drag_after_resume'

    Get-Shell 'input keyevent KEYCODE_HOME' | Out-Null; Start-Sleep 3
    Get-Shell "am kill $package" | Out-Null; Start-Sleep 3; Step 'background process kill'
    Launch; Start-Sleep 8; Step 'start after kill'; Shot '21_after_kill'
    Get-Shell 'input keyevent KEYCODE_BACK' | Out-Null; Start-Sleep 4; Step 'back key'
    Launch; Start-Sleep 8; Step 'start after back key'; Shot '22_after_back'
}
finally {
    Stop-Process -Id $logcat.Id -Force -Confirm:$false -ErrorAction SilentlyContinue
    Get-Shell 'cmd statusbar collapse' | Out-Null
    Get-Shell "am force-stop $package" | Out-Null
}
$bad = @(Select-String -Path "$OutDir\logcat.txt" -Pattern 'FATAL EXCEPTION|Fatal signal|SCRIPT ERROR|USER ERROR|[EWF]/godot|ANR in com\.jellypop')
"error lines: $($bad.Count)" | Tee-Object $steps -Append
$bad | Select-Object -First 20 | ForEach-Object { $_.Line } | Add-Content $steps
