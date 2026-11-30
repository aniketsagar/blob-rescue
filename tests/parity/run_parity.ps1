<#
.SYNOPSIS
  Checks that the Rust solver reproduces the GDScript reference solver.
.DESCRIPTION
  1. builds the replay binary, 2. records reference traces with Godot, 3. replays
  them in Rust, 4. replays again with a one-unit-in-the-last-place perturbation and
  requires that run to fail (proof that the comparison can fail).
  Exit code 0 only if the comparison passes and the perturbed run fails.
.EXAMPLE
  pwsh tests/parity/run_parity.ps1 -Quick
  pwsh tests/parity/run_parity.ps1 -OutDir C:\temp\parity -Keep -Report parity.txt
#>
param(
    [switch]$Quick,
    # Trace directory. The full set is several hundred MB.
    [string]$OutDir = (Join-Path ([IO.Path]::GetTempPath()) "jellypop-parity-$PID"),
    # Keep the traces afterwards.
    [switch]$Keep,
    # Also write the comparison report to this file.
    [string]$Report,
    [string]$Godot = $(if ($env:GODOT_CONSOLE) { $env:GODOT_CONSOLE } else { 'E:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' })
)
$ErrorActionPreference = 'Stop'
$project = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path

cargo build --release --manifest-path (Join-Path $project 'rust\Cargo.toml') -p jelly_physics_bench --bin parity
if ($LASTEXITCODE) { throw 'cargo build failed' }
$parity = Join-Path $project 'rust\target\release\parity.exe'

if (Test-Path $OutDir) {
    if (Get-ChildItem $OutDir -Force | Where-Object Extension -notin '.trace', '.phase') {
        throw "$OutDir contains other files; choose an empty directory."
    }
    Get-ChildItem $OutDir -File | Remove-Item -Force
}
$mode = if ($Quick) { 'quick' } else { 'full' }
& $Godot --headless --path $project --script res://tests/parity/dump_traces.gd -- "out=$($OutDir -replace '\\','/')" $mode 2>&1 |
    Where-Object { "$_" -match '^wrote |ERROR|SCRIPT ERROR|Parse Error' }
if ($LASTEXITCODE) { throw 'recording the traces failed' }

$result = & $parity $OutDir
$passed = $LASTEXITCODE -eq 0
$result
$control = & $parity $OutDir --perturb
$controlDetected = $LASTEXITCODE -eq 1
$controlLine = "negative control (one input value off by one ulp): " +
    $(if ($controlDetected) { 'detected, ' } else { 'NOT DETECTED, ' }) +
    ($control | Select-String '^whole step:').Line
$controlLine
if ($Report) { @($result) + $controlLine | Set-Content -Path $Report -Encoding utf8 }

if (-not $Keep) {
    Get-ChildItem $OutDir -File | Where-Object Extension -in '.trace', '.phase' | Remove-Item -Force
    if (-not (Get-ChildItem $OutDir -Force)) { Remove-Item $OutDir }
}
if ($passed -and $controlDetected) { exit 0 } else { exit 1 }
