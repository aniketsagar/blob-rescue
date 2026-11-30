<#
.SYNOPSIS
  Exports a Windows x86-64 release build that uses the native physics library, from a
  copy of the project. Nothing in the repository is changed.
.DESCRIPTION
  Copies the last commit (or, with -WorkingTree, the files on disk) to -OutDir, adds
  an export preset there and exports. -MainScene replaces the main scene, for the
  benchmark and soak scenes. Build the libraries first: pwsh rust/build.ps1
.EXAMPLE
  pwsh tests/export_windows.ps1 -OutDir C:\temp\jp-win
  pwsh tests/export_windows.ps1 -OutDir C:\temp\jp-soak -MainScene res://tests/lab_soak.tscn
  C:\temp\jp-soak\build\jellypop.exe --headless --fixed-fps 60 -- minutes=60
#>
param(
    [Parameter(Mandatory)][string]$OutDir,
    [string]$MainScene,
    [switch]$WorkingTree,
    [string]$Godot = $(if ($env:GODOT_CONSOLE) { $env:GODOT_CONSOLE } else { 'E:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' })
)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if ((Test-Path $OutDir) -and (Get-ChildItem $OutDir -Force)) { throw "$OutDir is not empty." }
$dlls = Join-Path $repo 'bin\windows\jelly_physics.*.dll'
if (-not (Test-Path $dlls)) { throw 'Missing the Windows libraries - run: pwsh rust/build.ps1' }
$project = Join-Path $OutDir 'project'
New-Item -ItemType Directory -Force $project, (Join-Path $OutDir 'build') | Out-Null
$items = 'project.godot', 'icon.svg', 'icon.svg.import', 'scenes', 'scripts', 'tests', 'bin'
if ($WorkingTree) {
    foreach ($item in $items) { Copy-Item (Join-Path $repo $item) $project -Recurse }
}
else {
    $archive = Join-Path $OutDir 'source.zip'
    git -C $repo archive --format=zip "--output=$archive" HEAD @items
    if ($LASTEXITCODE) { throw 'git archive failed' }
    Expand-Archive $archive $project
}
New-Item -ItemType Directory -Force (Join-Path $project 'bin\windows'), (Join-Path $project '.godot') | Out-Null
Copy-Item $dlls (Join-Path $project 'bin\windows') -Force
'res://bin/jelly_physics.gdextension' | Set-Content (Join-Path $project '.godot\extension_list.cfg')
if ($MainScene) {
    $projectFile = Join-Path $project 'project.godot'
    (Get-Content $projectFile -Raw) -replace 'run/main_scene="[^"]*"', "run/main_scene=`"$MainScene`"" |
        Set-Content $projectFile -NoNewline
}
# Tests ship only when one of them is the main scene.
$exclude = if ($MainScene -like 'res://tests/*') { 'docs/*, images/*, build/*, rust/*' } else { 'tests/*, docs/*, images/*, build/*, rust/*' }
@"
[preset.0]

name="windows"
platform="Windows Desktop"
runnable=true
custom_features=""
export_filter="all_resources"
include_filter=""
exclude_filter="$exclude"
export_path=""
script_export_mode=2

[preset.0.options]

binary_format/architecture="x86_64"
binary_format/embed_pck=false
"@ | Set-Content (Join-Path $project 'export_presets.cfg')

& $Godot --headless --path $project --import *> (Join-Path $OutDir 'import.log')
if ($LASTEXITCODE) { throw 'Godot import failed (import.log)' }
$exe = Join-Path $OutDir 'build\jellypop.exe'
$log = Join-Path $OutDir 'export.log'
& $Godot --headless --path $project --export-release windows $exe *> $log
$errors = @(Select-String -Path $log -Pattern '^ERROR').Count
if (-not (Test-Path $exe)) { throw 'no executable was produced (export.log)' }
Get-ChildItem (Join-Path $OutDir 'build') | ForEach-Object { "{0,12} bytes  {1}" -f $_.Length, $_.Name }
"errors in export log: $errors"
$native = Join-Path $OutDir 'build\jelly_physics.release.dll'
if (-not (Test-Path $native)) { 'FAIL: the native library was not exported'; exit 1 }
"native library: $((Get-FileHash $native).Hash -eq (Get-FileHash (Join-Path $repo 'bin\windows\jelly_physics.release.dll')).Hash ? 'the release build' : 'NOT the release build')"
if ($errors) { exit 1 }
