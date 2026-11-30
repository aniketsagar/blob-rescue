# SESSION-012: Rust migration, checkpoint 6 (Android ARM64 preparation)

## 1. Session Metadata
- Session: 012
- Date: 2026-12-01
- Objective: build the native library for Android and prepare device validation.
- Starting branch / commit: `feature/rust-physics-engine` / `fb96fe8`
- Ending commit: the commit containing this report (`build(android): prepare Rust physics ARM64 integration`)
- **Device validation: PENDING. No phone was connected. Nothing in this report says that anything runs on Android.**

## 2. Objective and Scope
- Intended outcome: ARM64 libraries, test APKs, device scripts.
- Owner approval (2026-12-01): install NDK 29.0.14206865 under `E:\Android\Sdk\ndk` and the Rust target `aarch64-linux-android`; preserve existing SDK components, Godot and templates; avoid global environment changes; verify the toolchain with a minimal library first; verify Windows afterwards; stop on any unexpected system change.
- Out of scope: any change to the solver or game.

## 3. Initial State
NDK, Android Rust target and cargo-ndk absent.

## 4. Implementation Summary
- Toolchain installed as recorded in `docs/architecture/ANDROID-TOOLCHAIN.md`. Only changes: `E:\Android\Sdk\ndk` added, one rustup target added.
- `bin/jelly_physics.gdextension`: Android arm64 entries.
- `tests/android/`: `device_benchmark.gd/.tscn` (physics and on-screen cases in repeated rounds), `export_apk.ps1` (test APKs from a copy of the project), `run_on_device.ps1` (native binaries or app; records CPU limit, battery, charging, thermal status, memory).
- `rust/build.ps1 -Android` existed since checkpoint 3; first used now, unchanged.

## 5. Architectural Decisions
- **D-012-1: test APKs use their own package names** (`com.jellypop.rustbench.*`, `com.jellypop.rustgame.*`), so no installed JellyPop app is replaced. The device script refuses other packages.
- **D-012-2: debug-keystore signing,** also for release builds. These are not publishable.
- **D-012-3: exports come from a copy of the last commit** by default; the repository's `export_presets.cfg` is not touched.
- **D-012-4: two device routes:** standalone binaries (solver speed and ARM64 parity without Godot) and the app (whole engine).

## 6. Verification and Testing

### 6.1 Toolchain and build
| Check | Result |
|---|---|
| SHA-256 of SDK, Godot editor, templates, settings, user and machine environment, user `.android` before and after install | PASS [V]: only `ndk` and the Rust target are new |
| No licence prompt; `sdkmanager` writes redirected for its process | [V] |
| Minimal ARM64 library: architecture, 16 KB alignment, system libraries only, exported symbol | PASS [V] |
| `rust/build.ps1 -Android` | PASS [V]: debug 3.9 MB, release 3.0 MB, AArch64, 16 KB, `gdext_rust_init` exported |
| Standalone ARM64 `jelly_physics_bench` and `parity` | built [V], not run |

### 6.2 Windows after the install (clean build in a new target directory) [V]
| Check | Result |
|---|---|
| `cargo fmt --check`, `clippy -D warnings` | PASS |
| Debug and release builds from nothing | PASS (2 min 37 s, 3 min 44 s) |
| `cargo test --release` | PASS, 58/58 |
| `run_tests`, `run_native_backend_tests` (57), `run_backend_tests` (31), `run_render_invalidation_tests` (108, uncommitted) | PASS |
| Collision suite: full on Rust, quick on GDScript | PASS |
| Main scene, 300 frames; quick parity with negative control | PASS |

### 6.3 APKs, from the staged tree [V]
| APK | Size | SHA-256 (first 16) |
|---|---:|---|
| benchmark debug | 32,492,630 | `D2713BFE88C0E776` |
| benchmark release | 29,784,697 | `0912F646C3EDB594` |
| game debug | 32,371,219 | `E4BE868C3B24C455` |
| game release | 29,663,286 | `6EA9C4F63D1CF5BA` |

Each: export exit 0 with no errors in the log; contains `libjelly_physics.<config>.so` for arm64-v8a only; `zipalign -c -P 16` and `apksigner verify` pass; target SDK 36; debuggable only in debug builds. The game release APK lists the extension and carries the backend scripts, with no tests. APKs are not stored in the repository.

### 6.4 Device benchmark scene, on the desktop only
| Check | Result |
|---|---|
| Headless: physics rounds; screen cases skipped | PASS [V]; state hashes equal between backends |
| Windowed (RTX 3070), 16 jellies, 60 frames | PASS [V]: all four screen cases report |
| `run_on_device.ps1` without a phone | fails with a clear message [V] |

### 6.5 NOT RUN (no device)
Library loading on Android, ARM64 parity, device speed, FPS, CPU limit behaviour, thermal behaviour, memory, `run_on_device.ps1` against a phone. **The device script has never run against a device;** expect to fix details on first use.

### 6.6 How to run when the phone is available
```powershell
pwsh rust/build.ps1 -Android -NdkHome E:\Android\Sdk\ndk\29.0.14206865
pwsh tests/parity/run_parity.ps1 -Quick -Keep -OutDir C:\temp\jp-traces
pwsh tests/android/run_on_device.ps1 -Mode native -Traces C:\temp\jp-traces -SoakSeconds 600 -OutDir C:\temp\jp-native
pwsh tests/android/export_apk.ps1 -Kind benchmark -OutDir C:\temp\jp-bench
pwsh tests/android/run_on_device.ps1 -Mode app -Apk C:\temp\jp-bench\apk\jellypop-benchmark-release.apk -OutDir C:\temp\jp-app
```
The app run lasts at least 12 minutes, past the point (about 7 minutes) where the earlier experiment saw the CPU capped. Compare results only between samples with the same CPU limit, from `samples.csv`. All runs charge over USB unless wireless debugging is used.

Pass criteria: `parity_arm64.txt` ends in `PARITY PASSED`; every `JB|physics` line has `agrees=true`; hashes match the desktop's for the same case where tick counts match; `JB|done` with `failures=0`; physics targets from the migration plan.

## 7. Issues and Limitations
- Found and fixed: the export script first removed the Windows libraries from its copy, giving seven editor errors per export; the device scene hung headless waiting for render signals; two script paths were corrupted by an editing mistake and repaired before first use.
- Godot notes "Could not find version of build tools that matches Target SDK, using 35.0.1" (target 36). No SDK component was added for this.
- The parity run on ARM64 compares Rust on ARM64 with **desktop** GDScript traces.
- `sdkmanager` is reported deprecated by its own output.

## 8. Git Checkpoint
Files: `bin/jelly_physics.gdextension`, `tests/android/`, `docs/architecture/ANDROID-TOOLCHAIN.md`, this report.

## 9. Next Steps
Checkpoint 7. Device validation whenever the phone is connected.

## 10. Session Summary
The Android toolchain was installed with no changes beyond the NDK folder and one Rust target, and Windows still builds and passes. ARM64 libraries and four test APKs build and pass static checks. Nothing has run on a phone.
