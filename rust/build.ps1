<#
.SYNOPSIS
  Builds the native physics library and copies it to bin/ for Godot.
.EXAMPLE
  pwsh rust/build.ps1                 # Windows debug and release
  pwsh rust/build.ps1 -Android        # also Android arm64 (needs the NDK)
.NOTES
  Close the Godot editor if a copy fails: Windows locks a loaded DLL.
  Debug builds are optimised too (see Cargo.toml); they keep debug assertions.
#>
param(
    [switch]$Android,
    # NDK directory, for example E:\Android\Sdk\ndk\<version>.
    [string]$NdkHome = $env:ANDROID_NDK_HOME,
    # Minimum Android API level the library supports.
    [int]$AndroidApi = 24
)
$ErrorActionPreference = 'Stop'
$rust = $PSScriptRoot
$bin = Join-Path (Split-Path $rust -Parent) 'bin'

function Build-Physics([string[]]$CargoArgs) {
    cargo build --manifest-path (Join-Path $rust 'Cargo.toml') -p jelly_physics_gdextension @CargoArgs
    if ($LASTEXITCODE) { throw "cargo build failed: $CargoArgs" }
}

function Copy-Library([string]$From, [string]$To) {
    New-Item -ItemType Directory -Force (Split-Path $To -Parent) | Out-Null
    Copy-Item $From $To -Force
    Write-Host "  -> $To ($([math]::Round((Get-Item $To).Length / 1MB, 2)) MB)"
}

function Register-Extension {
    # Godot 4.7.2 segfaults at exit when a headless `--import` discovers a GDExtension
    # for the first time (godotengine/godot#123511, godot-rust/gdext#1711). Listing it
    # beforehand avoids that. Godot maintains this file itself afterwards.
    $project = Split-Path $rust -Parent
    $list = Join-Path $project '.godot\extension_list.cfg'
    $entry = 'res://bin/jelly_physics.gdextension'
    if ((Test-Path $list) -and ((Get-Content $list) -contains $entry)) { return }
    New-Item -ItemType Directory -Force (Split-Path $list -Parent) | Out-Null
    Add-Content -Path $list -Value $entry
    Write-Host "  -> registered the extension in .godot\extension_list.cfg"
}

Register-Extension

if ($IsWindows -ne $false) {
    foreach ($config in 'debug', 'release') {
        Build-Physics $(if ($config -eq 'release') { , '--release' } else { @() })
        Copy-Library (Join-Path $rust "target\$config\jelly_physics_gdextension.dll") `
            (Join-Path $bin "windows\jelly_physics.$config.dll")
    }
}

if ($Android) {
    if (-not $NdkHome -or -not (Test-Path $NdkHome)) {
        throw 'Android build: pass -NdkHome <ndk directory> or set ANDROID_NDK_HOME.'
    }
    $target = 'aarch64-linux-android'
    if ((rustup target list --installed) -notcontains $target) {
        throw "Android build: the Rust target is missing. Install it with: rustup target add $target"
    }
    $toolchain = Join-Path $NdkHome 'toolchains\llvm\prebuilt\windows-x86_64\bin'
    $linker = Join-Path $toolchain "aarch64-linux-android$AndroidApi-clang.cmd"
    if (-not (Test-Path $linker)) { throw "Android build: linker not found: $linker" }
    $env:CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER = $linker
    # 16 KB page alignment, required for apps targeting Android 15 and later.
    # NDK r28+ does this by default; the flag also covers older ones.
    $env:CARGO_TARGET_AARCH64_LINUX_ANDROID_RUSTFLAGS = '-C link-arg=-Wl,-z,max-page-size=16384'
    foreach ($config in 'debug', 'release') {
        $cargoArgs = @('--target', $target)
        if ($config -eq 'release') { $cargoArgs += '--release' }
        Build-Physics $cargoArgs
        $out = Join-Path $bin "android\arm64-v8a\libjelly_physics.$config.so"
        Copy-Library (Join-Path $rust "target\$target\$config\libjelly_physics_gdextension.so") $out
        $strip = Join-Path $toolchain 'llvm-strip.exe'
        if (Test-Path $strip) { & $strip --strip-unneeded $out }
    }
}
