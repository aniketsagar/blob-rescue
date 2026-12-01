# Drag engagement check: one jelly, drag from inside it, screenshot mid-drag; repeat after home/relaunch.
param([Parameter(Mandatory)][string]$Package, [Parameter(Mandatory)][string]$OutDir, [string]$Serial = '<device-serial>', [string]$Adb = 'E:\Android\Sdk\platform-tools\adb.exe')
$ErrorActionPreference = 'Stop'
if ($Package -notlike 'com.jellypop.rustgame.*') { throw 'unexpected package' }
New-Item -ItemType Directory -Force $OutDir | Out-Null
function Get-Shell([string]$c) { ((& $Adb -s $Serial shell $c 2>&1) -join "`n").Trim() }
if ((Get-Shell 'dumpsys window | grep isKeyguardShowing') -notmatch 'isKeyguardShowing=false') { throw 'The phone is locked.' }
function Shot($n) { Get-Shell 'screencap -p /data/local/tmp/jp-shot.png' | Out-Null; & $Adb -s $Serial pull /data/local/tmp/jp-shot.png "$OutDir\$n.png" | Out-Null; Get-Shell 'rm -f /data/local/tmp/jp-shot.png' | Out-Null }
$activity = (Get-Shell "cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER $Package") -split "`n" | Select-Object -Last 1
function Launch { Get-Shell "am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -n $activity" | Out-Null }
function Drag($tag, $x = 540) {
    $d = Start-Process $Adb -ArgumentList '-s', $Serial, 'shell', 'input', 'swipe', "$x", '1880', '300', '900', '5000' -PassThru -NoNewWindow
    Start-Sleep -Milliseconds 3500; Shot "${tag}_mid"; $d.WaitForExit(); Start-Sleep 4; Shot "${tag}_released"
}
try {
    Get-Shell "am force-stop $Package" | Out-Null; Launch; Start-Sleep 8; Shot '0_start'; $first = Get-Shell "pidof $Package"
    Drag '1_drag'
    Get-Shell 'input keyevent KEYCODE_HOME' | Out-Null; Start-Sleep 8; Launch; Start-Sleep 3
    Drag '2_after_resume' 250
    "pid before=$first after=$(Get-Shell "pidof $Package")"
}
finally { Get-Shell "am force-stop $Package" | Out-Null }
