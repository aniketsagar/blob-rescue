# Android toolchain for the native physics library

**Installed:** 2026-12-01, on the owner's approval, on the Windows development machine. Evidence: **[V]** verified that day.

## 1. What was installed [V]

| Item | Version | Location | Size |
|---|---|---|---|
| Android NDK (side by side) | r29, `29.0.14206865` | `E:\Android\Sdk\ndk\29.0.14206865` | 2.34 GB, 8,777 files |
| Rust standard library for Android | target `aarch64-linux-android`, toolchain 1.95.0 | `%USERPROFILE%\.rustup\toolchains\stable-x86_64-pc-windows-msvc\lib\rustlib\aarch64-linux-android` | 127 MB |

Commands:

```powershell
# Process-local only, so sdkmanager writes nothing into the user profile:
$env:ANDROID_USER_HOME = '<temporary folder>\.android'
$env:SDKMANAGER_OPTS   = '-Duser.home=<temporary folder>'
& E:\Android\Sdk\cmdline-tools\latest\bin\sdkmanager.bat --sdk_root=E:\Android\Sdk --install 'ndk;29.0.14206865'
rustup target add aarch64-linux-android
```

`sdkmanager` 22.0 reports that it is deprecated in favour of the `android` command-line tool. No licence prompt appeared; the SDK licences were already accepted.

**Why r29:** Godot 4.7.2's own Android build configuration (`platform/android/java/app/config.gradle`) sets `ndkVersion` 29.0.14206865. The 4.7 export guide names r28b, which should also work for this library [not tried].

## 2. What changed, and what did not [V]

SHA-256 of every file was recorded before and after.

| Item | Result |
|---|---|
| SDK folder | one new entry, `ndk`; all 11,498 other files identical (the installer's `.temp` is empty) |
| Rust toolchain | one added target; toolchain version unchanged |
| Godot editor folder, export templates, editor settings | identical |
| User and machine environment variables | identical |
| `%USERPROFILE%\.android` (excluding virtual devices, not examined) | identical |

The only change outside `E:\Android\Sdk` is the Rust target, which rustup keeps in its own folder.

## 3. Build configuration

`rust/build.ps1 -Android` sets these for its own process only:

| Variable | Value |
|---|---|
| `CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER` | `<ndk>\toolchains\llvm\prebuilt\windows-x86_64\bin\aarch64-linux-android24-clang.cmd` |
| `CARGO_TARGET_AARCH64_LINUX_ANDROID_RUSTFLAGS` | `-C link-arg=-Wl,-z,max-page-size=16384` |

```powershell
pwsh rust/build.ps1 -Android -NdkHome E:\Android\Sdk\ndk\29.0.14206865
```

Minimum API level 24 (Godot 4.7.2's template minimum). Nothing needs `ANDROID_NDK_HOME` to be set permanently. `cargo-ndk` is not used.

## 4. Verification [V]

1. **Minimal library** (a throwaway crate outside the repository), built without the page-size flag: ELF64 AArch64 shared object; load segments aligned to `0x4000` (16 KB) by default; needs only `libc.so`, `libm.so`, `libdl.so`; exports its function; takes `sin`, `cos`, `atan2`, `pow` from Android's `libm`.
2. **Extension:**

| Library | Size | Machine | Alignment | Needs | Entry point |
|---|---:|---|---|---|---|
| `bin/android/arm64-v8a/libjelly_physics.debug.so` (stripped) | 3.9 MB | AArch64 | 16 KB | libc, libm, libdl | `gdext_rust_init` |
| `bin/android/arm64-v8a/libjelly_physics.release.so` (stripped) | 3.0 MB | AArch64 | 16 KB | libc, libm, libdl | `gdext_rust_init` |

3. **Windows afterwards:** recorded in `docs/session-log/reports/SESSION-012.md`.

Build time on this machine for Android: debug 7.5 min and release 6 min from nothing.

**Not verified here:** that the library loads or runs on a device.

## 5. Undo

```powershell
rustup target remove aarch64-linux-android
& E:\Android\Sdk\cmdline-tools\latest\bin\sdkmanager.bat --sdk_root=E:\Android\Sdk --uninstall 'ndk;29.0.14206865'
```
