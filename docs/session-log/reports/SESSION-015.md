# SESSION-015: Android device validation of the Rust physics engine

## 1. Session Metadata
- Session: 015
- Date: 2026-12-01 (afternoon, host-side preparation) to 2026-12-02 01:45 (device tests)
- Objective: run the outstanding device tests of the Rust migration (SESSION-012 §6.6, SESSION-014 F16) on a connected phone and compare the committed code with the working tree.
- Starting branch / commit: `feature/rust-physics-engine` / `74ddb25`
- Ending commit: not committed

Evidence tags: **[V]** measured or inspected in this session, with its file under `SESSION-015-data/` · **[R]** reported earlier, not re-run · **[A]** assumption.

## 2. Objective and Scope
Owner-approved order: (1) identify the device; (2) standalone Rust Android binaries; (3) committed Rust APK as the clean baseline; (4) sustained load with performance, thermal, memory and stability data; (5) build and test the working-tree version with `export_apk.ps1 -WorkingTree` for the renderer change; (6) compare and document. Do not commit, reset, clean, stash or merge; preserve the working tree, untracked files and existing reports; inspect the unproven device script first and change it minimally; stop if a test could overwrite user data or change settings unexpectedly; do not claim production readiness before runtime, lifecycle, interaction and sustained-load tests pass.

## 3. Initial State
- `HANDOVER.md`: nothing had run on Android; the device script had never run against a phone.
- Working tree: 6 modified files and untracked SESSION-004/005 work, as listed in `BASELINE-STATUS.md` §11. Fingerprint taken before any action; compared again after (section 8).

## 4. Implementation Summary
Only one repository file was changed: `tests/android/run_on_device.ps1` (31 lines, uncommitted). Found by reading the script before use:

| # | Problem | Change |
|---|---|---|
| 1 | Launched with `monkey`, which is known to unfreeze screen rotation (a settings change) [A: known Android behaviour, not tested here] | `am start -n <launcher activity>`, resolved with `cmd package resolve-activity` |
| 2 | Native mode never kept the screen on although the synopsis says so (timeout was 30 s) | Stay-awake set and restored in both modes |
| 3 | No check that the phone is unlocked | Refuses to run when the keyguard is showing [V: refused on the locked phone] |
| 4 | `rm -rf /data/local/tmp/jellypop` afterwards, even if it existed before | Refuses to run if the folder already exists |
| 5 | Error filter `E godot` can never match the `-v time` format (`E/godot`) | `E/godot` |

New test tools are in `SESSION-015-data/tools/` and not in the repository proper: `sustained_load.ps1`, `lifecycle.ps1`, `dragcheck.ps1`, `sheet.ps1`, `parse_app.py`, `parse_sustained.py`, `compare.py`. Username and device serial are redacted in the data folder.

## 5. Architectural Decisions
- **D-015-1:** `stay_on_while_plugged_in` was set 0 → 7 once for the whole session (the screen otherwise locked between steps, and the phone has a secure lock) and restored to 0 at the end [V]. Disclosed to the owner beforehand.
- **D-015-2:** Sustained load runs the real game over `adb input`, not the benchmark scene, because the benchmark scene is a measurement harness. Frame times come from SurfaceFlinger's presented-frame timestamps for the game surface; its frame rate agreed with the HUD's FPS in the trial run (89.1 against 89, 69.9 against 68).
- **D-015-3:** Committed and working-tree builds were compared in the same CPU state only (section 6.5), because the phone's CPU cap (6.7) changes every number.

## 6. Verification and Testing

### 6.0 Summary
| Check | Result |
|---|---|
| Device identity and environment | PASS (6.1) |
| Standalone Rust binaries on ARM64: parity, benchmark, 10-minute soak | PASS (6.2) |
| Committed benchmark APK, 2 rounds (about 15 min) | PASS, 0 failures (6.3) |
| Sustained load, 25 min, committed game, capped CPU | PASS (6.4) |
| Interaction (adb-driven) and lifecycle: home, resume, shade, recents, 90 s background, kill, back key | PASS (6.6) |
| Working-tree build: benchmark, 25 min sustained, interaction and lifecycle | PASS (6.5) |
| Screen lock or screen off, then resume | **NOT RUN** (needs the owner to unlock) |
| Hands-on playtest on the phone | **NOT RUN** (adb input is not a playtest) |
| Debug APKs on the device | **NOT RUN** (built and statically checked only) |
| Other devices, Android versions, 16 KB-page devices | **NOT RUN** |

### 6.1 Device [V]
Samsung SM-M526B (Galaxy M52 5G), device `m52xq`, SoC SM7325, Android 13 (API 33), build `TP1A.220624.014.M526BXXU1CVJ7`, arm64-v8a, 4 KB pages, Adreno 642L, 1080x2400 at 120 Hz, 7.5 GB RAM. Model, build and SoC match `ANDROID-DEBUG-RELEASE-PROFILING.md` §2; that report recorded no serial, so "the same physical unit" is likely but **not proven**. Started at 98-100% battery on USB, 31-32 °C, thermal status 0, no CPU limit. Owner confirmed no case.

Differences from the 15:00 reading, none caused by this session: the four older JellyPop packages (`game`, `profile`, `perfdbg`, `perfrel`) had been uninstalled and the screen timeout raised from 30 s to 10 min. Global, system and secure settings were identical at the start and the end of the device tests, and the only package change was the two test apps (`device/settings_start_vs_end.txt`).

### 6.2 Standalone ARM64 binaries (`native/`) [V]
- **Parity** (quick set, 52 scenarios, 26,458 ticks, ARM64 Rust against desktop GDScript traces): PASS, 0 structural mismatches, largest difference 4.4e-16. Position, previous position, velocity, bounds, centroid and contact points: 0 differing. Only `rotation` (up to 4.4e-16 rad) and near-zero rest offsets (4.6e-19) differ, as on desktop (desktop today: same maximum, fewer differing values). 0 of 52 scenarios are bit-identical, as on desktop.
- **State hashes**, ARM64 against desktop Rust (20 benchmark cases): identical.
- **Benchmark**, mean ms per tick, solver only, 3 repeats agreeing within 0.3%, 0 allocations: settled 0.08 / 0.20 / 0.40 / 0.63 / 0.89 and dragging 0.09 / 0.19 / 0.43 / 0.69 / 1.01 at 4 / 8 / 16 / 24 / 32 jellies.
- **Soak** 600 s, up to 16 jellies: 1,560,000 ticks (7.2 simulated hours), 0 non-finite rebuilds, 0 bodies outside the arena, at most 1 embedded particle at a checkpoint and 0 after rest. Heap depends only on jelly count (108-114 KB). Mean tick 297-408 µs per 10,000-tick window, first and last 31 windows both 385 µs. Worst single tick 5.5 ms. CPU limit stayed 2.4 GHz; battery 32.2-33.0 °C.
- Not covered: the full parity set (79 scenarios); no per-phase CPU limit data during the 3-minute benchmark (samples only between steps).

### 6.3 Committed benchmark APK (`app-committed/`, commit `74ddb25`) [V]
Release build, `com.jellypop.rustbench.release`, 2 rounds, 918 s, 0 failures, no crash, ANR or Godot error line, game in front at every check.
- **Physics only, in the app, Rust, mean ms per tick** (includes copying state): round 1 (full CPU speed) settled 0.55 / 0.81 / 1.13 and dragging 0.67 / 0.87 / 1.26 at 16 / 24 / 32 jellies; worst case capped (round 2): 32 jellies dragging mean 1.74, p95 2.10, max 2.21. The migration targets (16 and 24 jellies ≤ 4 ms, 32 ≤ 6 ms) are met with a margin of more than 3x in every case.
- All 48 physics cases: `agrees=true` (Rust and GDScript state hashes equal); the 24 hashes per build also equal the desktop's for the same scene.
- GDScript backend in the same app: 11.3-14.6 ms at 16, 18-19 ms at 24, 26-29 ms at 32 at full speed. Rust is 18-27x faster over the whole step (typically 21-24x). Solver alone: 0.41 ms against 0.55 ms for the whole step at 16 settled, so copying state is about a quarter of the Rust step [derived].
- **On screen** (Rust backend, the committed renderer that redraws every jelly): table in 6.5.

### 6.4 Sustained load, committed game (`sustained-committed/`) [V]
25 minutes, `com.jellypop.rustgame.release`, 16 jellies, scripted drags (40 s) alternating with rest (about 20 s), adb input. Capped CPU (1.77 GHz) from the first sample to the last.
- Same process for the whole run, never lost focus, 0 error lines (only 4 CPU-limit lines).
- Presented frames: drag median 68.0 FPS (range 53-69), rest 70.3 FPS; no trend over five 5-minute blocks (68.3 / 68.0 / 68.0 / 68.0 / 67.8). 2 of 260 drag samples contained a gap over 50 ms (worst 74.8 ms).
- Memory: PSS 230.8-237.1 MB, native heap 85.4-85.7 MB after the first 3 minutes, graphics 85.8 MB, all flat.
- Battery 34.1 → 35.8 °C, 100% on USB, thermal status 0. 15 screenshots show 16 normal jellies; none tangled.
- The HUD reported 0.88-0.98 ms physics (Rust).

### 6.5 Working tree against the committed code
**What differs.** `git diff` and a comparison of the two release APKs by entry: the game APK differs only in `jelly_renderer.gdc` (from the uncommitted `scripts/rendering/jelly_renderer.gd`, SESSION-005) plus signing files, the asset index and two scene files that also differ between two exports of the same source (export noise). `project.godot` and physics code are identical. The benchmark APK also contains the owner's untracked profiling scripts, which it does not run. Physics state hashes are identical between the builds in all 48 cases [V].

**On screen, Rust backend, benchmark scene** (`comparison_committed_vs_worktree.txt`). Only rows with the same CPU state in both runs are comparable.

| Jellies, scenario | CPU | FPS committed → working tree | Script ms | Note |
|---|---|---|---|---|
| 16 settled | full | 90.1 → 120.3 | 7.12 → 1.74 | 120 Hz is the display limit |
| 16 dragging | full | 87.2 → 120.4 | 7.40 → 4.11 | display limit |
| 24 settled | full | 57.0 → 120.5 | 11.64 → 2.46 | display limit |
| 24 dragging | full | 58.6 → 59.9 | 11.44 → 11.14 | no change |
| 32 settled | full | 43.6 → 116.5 | 15.36 → 2.40 | |
| 32 dragging | full | 42.5 → 43.2 | 15.81 → 15.61 | no change |
| 32 settled | capped | 32.7 → 96.1 | 20.18 → 3.28 | |
| 32 dragging | capped | 32.2 → 32.8 | 20.35 → 20.11 | no change |

Not like-for-like (the cap started later in the working-tree run, so these ran at full speed there): 16 settled and dragging, 24 settled (committed capped 58.5 / 57.9 / 41.9 FPS, working tree 120 FPS). 24 dragging ran partly capped (41.5 → 47.2 FPS). Dragging rows at 24 and 32 jellies differ by 1-2%, which is the noise level of this comparison. The render-server time rose in settled rows (3.0 → 5.3 ms at 16); it includes VSync waiting once the frame rate reaches the display limit, so it is not a cost [R, SESSION-005 §6.3].

**Sustained, 16 jellies, both capped for the whole 25 minutes, identical scripted input** (`sustained-worktree/`): drag median 68.0 → 82.4 FPS (range 53-69 → 73-121), rest 70.3 → 120.4 FPS. Memory flat (PSS 231.0-233.7 MB, native heap about 85.7 MB), same process throughout, 0 error lines, battery 33.9 → 34.9 °C, 15 screenshots show 16 normal jellies with no stale or torn drawing. 1 of 260 drag samples had a gap over 50 ms (83.0 ms). The HUD reported 1.03-1.19 ms physics (Rust), above the committed run's 0.88-0.98 ms with identical physics; the benchmark's physics-only rounds were equal (0.55 ms), and the screen case showed 0.71 → 1.09 ms at 16 settled. A likely cause is lower CPU clocks when the frame is less busy [A, not investigated].

### 6.6 Interaction and lifecycle, both builds (`lifecycle-*`, `dragcheck/`) [V]
Driven by adb, screenshots only while the game was in front. Same result on both builds: cold start shows the Rust backend; the Spawn button adds jellies (1 → 6); Pause shows PAUSED and freezes the jellies, a second press resumes; the Debug overlay draws and hides; the physics panel opens and closes; Reset returns to 1 jelly. A drag grabs and stretches a jelly and releases it, also after a background and resume. Home for 10 s and for 90 s, the notification shade, recent apps and five rapid home-and-return cycles keep the same process and the same pile, and the game keeps drawing and accepting input. A background kill then starts a fresh game (new process, 1 jelly: nothing is saved). **The back key closes the game with no confirmation** (default Godot behaviour; it was not changed). 0 error lines in either log.

Test flaw, found and corrected: the first lifecycle drags started at y=2050, below the floor, so they grabbed nothing. They were repeated from inside a jelly (`dragcheck/`). **In both 25-minute runs, two of the eight scripted drag starts (y=2000 and y=2050) were at or just below the floor and probably grabbed nothing**; the pile still moved every cycle, and both runs use the same list.

### 6.7 CPU cap (matters for every number above) [V]
- Cores 4-7 are limited in steps from 2.40 GHz (2.38, 2.21, 2.04, 1.86) to 1.77 GHz over about 50 seconds, the same limit as in `ANDROID-DEBUG-RELEASE-PROFILING.md` (logcat shows `limitCPUFreq` lines from the device-health service).
- Onset from a cool start (31-32 °C): 8.5 minutes (committed benchmark) and 10.9 minutes (working-tree benchmark) into continuous load. On a warm restart (trial run) the first reduction came after about 45 s and the full 1.77 GHz after about 85 s; both sustained runs began right after heavy load and were already capped at their first sample.
- The limit is lifted shortly after the load stops (within about a minute in the cool-down log, `host/cooldown.txt`) and can return quickly. The 10-minute native soak (one thread, no rendering) was never capped.
- Battery temperature stayed at 31-36 °C and Android's thermal status at 0 throughout, so neither predicts the cap.
- Capped, the committed renderer's frame cost at 16 jellies rose by about 1.6x in script time (7.1 → 11.5 ms), more than the 1.26-1.31x reported for rendering script earlier [R]; not investigated.

## 7. Issues and Limitations
- **Not tested:** screen lock or off then resume (the phone has a secure lock; I did not lock it because I could not unlock it); a human playtest and touch feel; debug APKs on the device; a release-signed build (all APKs use the debug keystore); other devices and Android versions; 16 KB-page devices (the library is 16 KB aligned, checked statically in SESSION-012); the full parity set on ARM64; ARM64 parity against GDScript run on the phone itself.
- **Production readiness is not claimed.** Runtime, interaction (adb-driven) and sustained-load checks passed on one device; lifecycle passed except screen lock; no human has played it.
- **Method limits:** one run per build and an A-then-B order, not A-B-A. Benchmark start temperatures were 31.1 and 32.5 °C. Frame data from SurfaceFlinger covers the last 127 frames at each sample (about 1-2 s every 5 s), so short hitches between samples are unseen; the `adb` sampling adds a small load, equal in both runs. The phone's clock runs 55 s ahead of the host (corrected when joining logs). `static_mem_mb` reads 0 in release builds; memory comes from `dumpsys meminfo`. Cores 0-3 limits are unreadable.
- **Observed, not investigated:** one 12.2 ms tick (mean 1.08 ms against 0.82 ms) in working-tree round 1, 24 jellies, chain; higher HUD physics time in the working-tree sustained run (6.5); the back key quits without confirmation; game state is not saved across a process kill.
- Rendering remains the limit for moving piles: at 24 and 32 jellies dragging, the script time (11-20 ms) alone exceeds the 60 FPS budget, with or without invalidation.
- **Correction to a statement made during this session:** I said the CPU cap "lifted after about 14 minutes idle". The cool-down log shows it lifted within about a minute of the load stopping; the 14 minutes was how long the phone took to cool to 32.5 °C.
- Phone left with `com.jellypop.rustbench.release` (committed-source build replaced by the working-tree build) and `com.jellypop.rustgame.release` (working-tree build) installed and force-stopped; `adb uninstall <package>` removes them. Stay-awake is restored to 0.
- `export_apk.ps1` is unchanged. Building the libraries rebuilt the Windows DLLs (ignored build output, hashes changed; the Android `.so` files were byte-identical).

## 8. Git Checkpoint
- Branch `feature/rust-physics-engine` at `74ddb25`, nothing staged, nothing committed, no stash.
- Compared with the fingerprint taken at the start: the tracked and untracked file lists and content hashes match, except the intended changes: `tests/android/run_on_device.ps1` (modified), this report, its data folder, and the `BASELINE-STATUS.md` edit (§0 of that file) made at the end of the session.
- Untracked and not committed: this report and `SESSION-015-data/` (9 MB, mostly screenshots).

## 9. Next Steps
1. Owner: hand playtest on the phone (the working-tree game build is installed) and the screen-lock test: lock, wait, unlock, and check that the jellies are drawn and move. Then `docs/MANUAL-TEST-CHECKLIST.md`.
2. Owner decisions: commit the renderer invalidation change (SESSION-005; it removes most settled-scene cost on the phone, none while a large pile is moving); commit or discard the device-script change; merge. `RUST-PHYSICS-ENGINE.md` §9 and §10 still say Android is unverified and have not been updated.
3. For moving piles at 24 and 32 jellies the next limit is the renderer (script time 11-20 ms), not physics (1.1-2.1 ms).
4. Optional: the cap's onset on normal play (not scripted load), a run on a second device, and a 16 KB-page device.

## 10. Session Summary
The Rust physics engine runs on the Galaxy M52 5G: ARM64 parity passes, the Rust tick is 0.4-1.7 ms for 16 to 32 jellies in the app (targets 4 and 6 ms), and 25 minutes of sustained load on both the committed and the working-tree build ran without errors or memory growth under the phone's CPU cap. The uncommitted renderer change raises settled frame rates to the display limit on the phone and leaves moving piles at 24 and 32 jellies unchanged. Screen lock, a hands-on playtest and other devices are untested, so Android is not declared production ready.
