<#
.SYNOPSIS
  Exports Android arm64 APKs (debug and release) that use the native physics library,
  from a copy of the project, and checks their contents.
.DESCRIPTION
  Nothing in the repository is changed: the last commit (or, with -WorkingTree, the
  files as they are on disk) is copied to -OutDir, where the
  export preset is written and, for -Kind benchmark, the main scene is replaced by the
  device benchmark, and for -Kind blob by the Blob Rescue prototype (its own package,
  so it installs next to the game). Both APKs are signed with Godot's debug keystore: they are test
  builds, not publishable ones. Build the libraries first:
    pwsh rust/build.ps1 -Android -NdkHome <ndk>
.EXAMPLE
  pwsh tests/android/export_apk.ps1 -Kind benchmark -OutDir C:\temp\jp-bench
  pwsh tests/android/export_apk.ps1 -Kind game -OutDir C:\temp\jp-game
  pwsh tests/android/export_apk.ps1 -Kind blob -OutDir C:\temp\jp-blob
#>
param(
    [Parameter(Mandatory)][ValidateSet('benchmark', 'game', 'blob')][string]$Kind,
    # Empty or not yet existing directory for the project copy and the APKs.
    [Parameter(Mandatory)][string]$OutDir,
    # Include uncommitted changes. The default is the last commit, for reproducibility.
    [switch]$WorkingTree,
    [string]$Godot = $(if ($env:GODOT_CONSOLE) { $env:GODOT_CONSOLE } else { 'E:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' }),
    [string]$Sdk = $(if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { 'E:\Android\Sdk' }),
    [string]$DebugKeystore = (Join-Path $env:APPDATA 'Godot\keystores\debug.keystore')
)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
if ((Test-Path $OutDir) -and (Get-ChildItem $OutDir -Force)) { throw "$OutDir is not empty." }
foreach ($config in 'debug', 'release') {
    $lib = Join-Path $repo "bin\android\arm64-v8a\libjelly_physics.$config.so"
    if (-not (Test-Path $lib)) { throw "Missing $lib - run: pwsh rust/build.ps1 -Android -NdkHome <ndk>" }
}
$project = Join-Path $OutDir 'project'
New-Item -ItemType Directory -Force $project, (Join-Path $OutDir 'apk') | Out-Null
$items = 'project.godot', 'icon.svg', 'icon.svg.import', 'scenes', 'scripts', 'sound', 'tests', 'bin'
if ($WorkingTree) {
    foreach ($item in $items) { Copy-Item (Join-Path $repo $item) $project -Recurse }
}
else {
    $archive = Join-Path $OutDir 'source.zip'
    git -C $repo archive --format=zip "--output=$archive" HEAD @items
    if ($LASTEXITCODE) { throw 'git archive failed' }
    Expand-Archive $archive $project
}
# The built libraries are not in git.
New-Item -ItemType Directory -Force (Join-Path $project 'bin\android\arm64-v8a') | Out-Null
Copy-Item (Join-Path $repo 'bin\android\arm64-v8a\libjelly_physics.*.so') (Join-Path $project 'bin\android\arm64-v8a') -Force
# The editor that runs the export loads the extension too; the DLLs are not put
# into the APK.
$dlls = Join-Path $repo 'bin\windows\jelly_physics.*.dll'
if (-not (Test-Path $dlls)) { throw 'Missing the Windows libraries - run: pwsh rust/build.ps1' }
New-Item -ItemType Directory -Force (Join-Path $project 'bin\windows') | Out-Null
Copy-Item $dlls (Join-Path $project 'bin\windows') -Force
$source = if ($WorkingTree) { "working tree at $(git -C $repo rev-parse --short HEAD)" } else { "commit $(git -C $repo rev-parse HEAD)" }
"source: $source" | Tee-Object (Join-Path $OutDir 'source.txt')
New-Item -ItemType Directory -Force (Join-Path $project '.godot') | Out-Null
# Listing the extension first avoids an engine crash on a first import (see rust/build.ps1).
'res://bin/jelly_physics.gdextension' | Set-Content (Join-Path $project '.godot\extension_list.cfg')

$projectFile = Join-Path $project 'project.godot'
$text = Get-Content $projectFile -Raw
# Android needs ETC2/ASTC import support.
if ($text -notmatch 'import_etc2_astc=true') {
    $text = $text -replace '\[rendering\]\r?\n', "[rendering]`n`ntextures/vram_compression/import_etc2_astc=true`n"
}
if ($Kind -eq 'benchmark') {
    $text = $text -replace 'run/main_scene="[^"]*"', 'run/main_scene="res://tests/android/device_benchmark.tscn"'
}
elseif ($Kind -eq 'blob') {
    $text = $text -replace 'run/main_scene="[^"]*"', 'run/main_scene="res://scenes/main/blob_rescue.tscn"'
}
Set-Content $projectFile $text -NoNewline

# The game and Blob Rescue ship without tests; the benchmark needs them.
$exclude = if ($Kind -ne 'benchmark') { 'tests/*, docs/*, images/*, build/*, rust/*' } else { 'docs/*, images/*, build/*, rust/*' }
$packages = @{ benchmark = @('com.jellypop.rustbench', 'JP Rust Bench'); game = @('com.jellypop.rustgame', 'JellyPop Rust'); blob = @('com.jellypop.blobrescue', 'Blob Rescue') }
$id, $label = $packages[$Kind]
$preset = foreach ($i in 0, 1) {
    $config = ('debug', 'release')[$i]
    @"
[preset.$i]

name="$config"
platform="Android"
runnable=$(($i -eq 0).ToString().ToLower())
custom_features=""
export_filter="all_resources"
include_filter=""
exclude_filter="$exclude"
export_path=""
script_export_mode=2

[preset.$i.options]

gradle_build/use_gradle_build=false
architectures/armeabi-v7a=false
architectures/arm64-v8a=true
architectures/x86=false
architectures/x86_64=false
version/code=1
version/name="0.1.0-rust-$config"
package/unique_name="$id.$config"
package/name="$label $config"
package/signed=true
package/app_category=2
screen/immersive_mode=true

"@
}
Set-Content (Join-Path $project 'export_presets.cfg') ($preset -join "`n")

# Process-local: release signing with the debug keystore (test builds only).
$env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH = $DebugKeystore
$env:GODOT_ANDROID_KEYSTORE_RELEASE_USER = 'androiddebugkey'
$env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD = 'android'

& $Godot --headless --path $project --import *> (Join-Path $OutDir 'import.log')
if ($LASTEXITCODE) { throw 'Godot import failed (import.log)' }
Add-Type -AssemblyName System.IO.Compression.FileSystem
$buildTools = (Get-ChildItem (Join-Path $Sdk 'build-tools') | Sort-Object Name | Select-Object -Last 1).FullName
$failed = $false
foreach ($config in 'debug', 'release') {
    $apk = Join-Path $OutDir "apk\jellypop-$Kind-$config.apk"
    $log = Join-Path $OutDir "export-$config.log"
    & $Godot --headless --path $project "--export-$config" $config $apk *> $log
    $exportExit = $LASTEXITCODE
    if (-not (Test-Path $apk)) { Get-Content $log | Select-String 'ERROR' | Select-Object -First 10; throw "export-$config produced no APK (exit $exportExit)" }
    "== $config : $apk"
    "   export exit $exportExit, errors in log: $(@(Select-String -Path $log -Pattern '^ERROR').Count)"
    "   size $((Get-Item $apk).Length) bytes, sha256 $((Get-FileHash $apk).Hash)"
    $zip = [IO.Compression.ZipFile]::OpenRead($apk)
    try { $libs = $zip.Entries | Where-Object FullName -like 'lib/*' | ForEach-Object { "$($_.FullName) ($($_.Length) bytes, stored $($_.Length -eq $_.CompressedLength))" } }
    finally { $zip.Dispose() }
    $libs | ForEach-Object { "   $_" }
    if (-not ($libs -match 'libjelly_physics')) { "   FAIL: the native physics library is not in the APK"; $failed = $true }
    if ($libs -match 'lib/(?!arm64-v8a)') { "   FAIL: unexpected architecture"; $failed = $true }
    & (Join-Path $buildTools 'zipalign.exe') -c -P 16 4 $apk
    "   16 KB zip alignment check: $(if ($LASTEXITCODE) { 'FAIL'; $failed = $true } else { 'PASS' })"
    & (Join-Path $buildTools 'apksigner.bat') verify $apk *> $null
    "   signature check: $(if ($LASTEXITCODE) { 'FAIL'; $failed = $true } else { 'PASS' })"
    $badging = & (Join-Path $buildTools 'aapt2.exe') dump badging $apk
    "   " + (($badging | Select-String "^package:|^sdkVersion|^targetSdkVersion|^native-code" | ForEach-Object Line) -join ' | ')
    "   debuggable: $([bool]($badging -match 'application-debuggable'))"
}
if ($failed) { exit 1 }
