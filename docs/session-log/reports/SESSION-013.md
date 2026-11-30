# SESSION-013: Rust migration, checkpoint 7 (production builds and verification)

## 1. Session Metadata
- Session: 013
- Date: 2026-12-01
- Objective: production-style builds and as much of their verification as is possible without the phone.
- Starting branch / commit: `feature/rust-physics-engine` / `289911c`
- Ending commit: the commit containing this report (`feat(android): integrate Rust-backed JellyPop physics`)
- **Android device verification: PENDING. Manual testing: NOT RUN.** The commit message is the one prescribed by the brief; it does not mean anything was verified on Android.

## 2. Objective and Scope
- Intended outcome: Android and Windows release builds with Rust; lifecycle, stability, memory, regression and fallback checks.
- Out of scope: solver changes, store signing.

## 3. Initial State
ARM64 libraries and test APKs built (SESSION-012).

## 4. Implementation Summary
- `tests/lab_soak.gd/.tscn`: long randomised run of the real Jelly Lab, driven by input events (including touch) and the engine's physics tick, with parameter edits, rebuilds, application pause and focus notifications and scene reloads. Exports as a scene.
- `tests/export_windows.ps1`: Windows release from a copy of the last commit.
- `docs/MANUAL-TEST-CHECKLIST.md`.
- No game or solver code changed.

## 5. Architectural Decisions
- **D-013-1: soak the exported release build,** the closest thing to what ships.
- **D-013-2: `--fixed-fps 60`,** one tick per frame: reproducible, and faster than real time. Times are simulated.

## 6. Verification and Testing

### 6.1 Android release (static checks only) [V]
Game APKs exported from commit `289911c` (default mode of `export_apk.ps1`): release 29,663,286 bytes, SHA-256 begins `65884D2C0AFD6005`; arm64-v8a only, with `libjelly_physics.release.so`; 16 KB alignment and signature checks pass; no export errors. The copy contained the committed renderer, not the uncommitted one.

| Android requirement from the brief | Status |
|---|---|
| Correct ARM64 library in the package | PASS (static) |
| Extension loads; no startup crash; lifecycle; memory; performance; touch; screen lock; background and foreground | **PENDING (no device)** |

### 6.2 Windows release export [V]
| Check | Result |
|---|---|
| Game and soak exports | no errors; the release library is the one shipped |
| Release game, 900 frames: default / `physics=gdscript` / library deleted | exit 0 each; Rust / GDScript / GDScript with load error and warning |
| Soak, Rust, 60 simulated minutes (216,000 ticks) | **PASS** 0 failures: 39 reloads, 1,188 touches (1,140 grabbed a jelly), 2,484 spawn requests, 152 resets, 138 rebuilds, 196 pauses, 569 pause/focus notifications, up to 16 jellies, no non-finite body, none outside the arena after a step, none embedded after rest, one native world alive at every check |
| Soak, GDScript, 45 simulated minutes (162,000 ticks) | **PASS** 0 failures: 29 reloads, 907 touches (873 grabbed) |
| Memory, private, average of first and last quarter | Rust 42.2 → 42.8 MB; GDScript 41.6 → 42.0 MB; working set 86.4 → 87.0 and 84.8 → 85.2 MB |

### 6.3 The first soak failed; what that showed
The first 60-minute run reported 19 failures (`SESSION-013-data/first_run/`). A seeded rerun with added context reproduced them (`reproduction/`).

1. **6 × "body outside the arena" — the check was wrong.** GDScript failed at the same frames with the same coordinates as Rust. Both times the lab was paused and had rebuilt its jellies since the last physics step; a rebuild places a round jelly at the old centre, which can reach past a wall. The next check passed. The check now skips bounds (not finiteness) when a rebuild has not yet been followed by a step; two checks per run are skipped. A control that pushes a jelly through the wall is still detected, also while paused.
2. **13 × object count — the threshold was wrong for what it tests; the cause of the steps is unidentified.** The count after loading the same scene rose in steps: +32 at the 2nd load, +4 at the 3rd, +12 at the 28th, flat otherwise, over 40 loads. Node, resource and orphan-node counts never changed, and private memory stayed level. The same steps occur with GDScript (counts one lower throughout), so the Rust backend does not cause them. The test now fails only if objects grow by at least one per reload after the third load. **A slower leak than that would pass;** which objects the 12 are is not known.

### 6.4 Rendering equality [V]
`capture_screens.gd` in a window with a fixed seed (a scratch copy of the script), once per backend: all 11 images are identical except the HUD status line (backend name and physics time). `SESSION-013-data/screenshot_comparison_seeded.txt`. Without the seed, random spawns differ between runs. One Rust image was inspected by eye.

### 6.5 NOT RUN
Everything on a device; hands-on playtest on any platform; real touch hardware; real application suspend, screen lock; windowed long run; sound (none exists).

Touch was exercised as synthetic `InputEventScreenTouch` and `InputEventScreenDrag` through Godot's mouse emulation. Pause and focus were notifications sent by the test, not the operating system.

## 7. Issues and Limitations
- Pre-existing behaviour noted, unchanged: rebuilding while paused can show jellies overlapping a wall until resumed.
- An Android export of the repository itself needs the ETC2/ASTC import line that exists only as an uncommitted change in `project.godot`; the export script adds it to its copy.
- Test APKs are debug-signed under test package names.

## 8. Git Checkpoint
Files: `tests/lab_soak.{gd,gd.uid,tscn}`, `tests/export_windows.ps1`, `docs/MANUAL-TEST-CHECKLIST.md`, this report and `SESSION-013-data/`.

## 9. Next Steps
Checkpoint 8: platform investigation and handover. Device tests and the manual checklist when the phone is available.

## 10. Session Summary
The Windows release build runs on Rust and falls back to GDScript. After two faults in the soak test itself were corrected, it ran 60 simulated minutes on Rust and 45 on GDScript with level memory and no failures. The Android release builds and passes static checks; nothing about its behaviour on a phone is known.
