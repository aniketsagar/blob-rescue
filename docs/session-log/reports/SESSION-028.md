# SESSION-028: recovery inspection, SESSION-027 commit, Android build on the M52

## 1. Session Metadata
- Session: 028
- Date: 2026-12-17
- Objective: establish the state after a power outage, commit and push SESSION-027, build it for Android and check it on the Galaxy M52.
- Starting branch / commit: `main` / `d53b414` (SESSION-026 and 027 work uncommitted)
- Ending commit: `d6998fa` (pushed). This report, its data, `BASELINE-STATUS.md` and `HANDOVER.md` are not committed.

## 2. Objective and Scope
- Intended outcome: an inspection-only audit; then, on the owner's requests, commit and push, an Android build from the current tree, install and a sanity check.
- Explicitly out of scope: gameplay, physics and test changes.

## 3. Initial State
- `main` = `origin/main` = `d53b414`, with 5 modified and 13 untracked files (SESSION-026 and 027).
- Windows had booted at 12:46; the last Godot log before that was 12:35.

## 4. Implementation Summary
- No gameplay, physics or test code changed.
- Audit: no lock files or unfinished git operation, `git fsck` clean, no empty (other than two `.gdignore`) or NUL-filled source files, no TODO/FIXME markers, physics tree hashes equal to `PHYSICS_VERSION.md`.
- Commit `d6998fa`: the blast push, its tests, and the SESSION-026 and 027 records, with the "not committed" notes removed from three documents first. Pushed to `origin/main`.
- Android: built from a copy of the repository in `E:\dev\builds\blob-rescue\android-d6998fa\src` (NDK r29, `rust/build.ps1 -Android`, `tests/android/export_apk.ps1 -WorkingTree`). APKs in `..\out\apk\`, device logs and screenshots in `..\logs\` (not in git).
- Installed `com.jellypop.blobrescue.debug` on the M52 (SM-M526B, Android 13). The release APK was built and not installed. No Blob Rescue or JellyPop package was on the phone before the install.

## 5. Architectural Decisions
None.

## 6. Verification and Testing
PC checks ran on a scratch copy of the working tree before the commit (same code as `d6998fa`).

| Check | Command / method | Result | Evidence |
|---|---|---|---|
| Rust build (Windows) | `rust/build.ps1` | PASS | console |
| Rust tests | `cargo test` | PASS 58/58 | console |
| Format and lint (not project-configured) | `cargo fmt --check`, `cargo clippy` | clean | console |
| Import, editor load | `--import`, `--editor --quit` | PASS | console |
| Blob suite | `run_blob_tests.gd`, rust and gdscript | PASS 107/107 each | console |
| Native suite | `run_native_backend_tests.gd` | PASS 57/57 (`ERROR` lines are its bad-argument checks) | console |
| Windowed audio check | `run_blob_audio_check.gd` | PASS 33/33 | console |
| Windows export, headless boot | `export_windows.ps1 -WorkingTree` | PASS | console |
| Android export, debug and release | `export_apk.ps1 -WorkingTree` | PASS: 0 errors, arm64-v8a only, native library present, signature and 16 KB alignment PASS; one themed-icon resource warning | `SESSION-028-data/android_export.txt` |
| M52: launch | `adb`, debug APK | PASS, `physics backend = rust` | `android_logcat_godot.txt` |
| M52: shooting, damage, win (twice), failure | scripted `adb` input | PASS | `m52_win.png`, `m52_failure.png` |
| M52: restart, pause, resume, Home and return | scripted `adb` input | PASS; returns paused in the same process | build folder `logs\` |
| M52: Music and SFX buttons | scripted `adb` input | PARTIAL: labels toggle; an audio player was reported started; not listened to | |
| M52: errors in logcat | Godot errors, fatal exceptions | none | |
| M52: resource use, one reading, debug build | `dumpsys meminfo`, `top` | about 250 MB PSS, 89% of one core | |
| Hands-on play, listening, release APK on a device | | NOT RUN | |

## 7. Issues and Limitations
- The sanity check used scripted input. It says nothing about how the blast push feels.
- ADB authorisation on the phone dropped twice (the ADB server restarted); approving with "Always allow" was needed again.
- Outstanding: `README.md` still says 74 checks and that blasts don't push babies; no tests for fuse, floor or ceiling detonation or for two bombs in flight.
- Corrections to earlier reports: none. `BASELINE-STATUS.md` listed the `c0032c8` release APK as installed on the M52; it was not on the phone today (cause unknown).

## 8. Git Checkpoint
- `main` = `origin/main` = `d6998fa`. Uncommitted: this report, `SESSION-028-data/`, `HANDOVER.md`, `BASELINE-STATUS.md`.

## 9. Next Steps
- Owner playtests the blast push on the M52; then decides what movement should score.

## 10. Session Summary
The outage cost no work. SESSION-027 is committed and pushed, and a debug build of it runs on the M52 with Rust physics and passed a scripted sanity check. Human playtest is still outstanding.
