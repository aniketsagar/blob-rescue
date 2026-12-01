# Handover

**Written:** 2026-11-30. Work paused after the Android debug-vs-release profiling report was delivered to the owner.

This is the short "pick up here" note. History belongs in `reports/`, current state in `BASELINE-STATUS.md`. Replace this file when work pauses.

## How to resume
> Read CLAUDE.md, docs/session-log/HANDOVER.md, BASELINE-STATUS.md, docs/architecture/ANDROID-DEBUG-RELEASE-PROFILING.md, PHYSICS-ALGORITHM-AUDIT-VERIFICATION.md and SESSION-005 (including the corrections in §11). Check git status, then give me a context summary. Don't implement anything until I approve.

## Where we are
- `main` at `6aba44a`, level with the last known `origin/main` (not fetched). **Nothing from SESSION-004 onwards is committed.** At pause: 7 modified, 47 untracked files, 0 staged, no stash.
- **Latest task:** debug-vs-release profiling on the Galaxy M52 at 16, 24 and 32 jellies (2026-11-29 to 30). Report: `docs/architecture/ANDROID-DEBUG-RELEASE-PROFILING.md`. **Awaiting the owner's review.** No code or architecture change is approved.
- The experiment ran in a scratch copy. Its only repository addition was the report; this note was rewritten afterwards, on request.
- **Reading order for the performance documents:** the profiling report's measurements replace the phone estimates in `PHYSICS-ALGORITHM-AUDIT.md` and its verification. Where the audit and verification disagree on anything else, use the verification (corrections C1–C14).
- **Not updated:** there is no SESSION-006 report, and `BASELINE-STATUS.md` doesn't mention the audit, the verification or the profiling.
- Still awaiting the owner from earlier: rendering invalidation in `scripts/rendering/jelly_renderer.gd` (SESSION-005; epsilon 0.05 px; `invalidation_enabled = false` restores the old path).

## Main results (measured on the M52; full tables and caveats in the report)
Settled pile. **F** = full speed, **C** = CPU capped (see below). Physics is the mean tick; FPS has invalidation on.

| Jellies | CPU | Physics ms, debug → release | FPS, debug → release | Redraw-all script ms, release |
|---|---|---|---|---|
| 16 | F | 15.8 → 11.6 | 7.4 → 61–63 | 7.3 |
| 16 | C | 21.4 → 15.8 | 5.4 → 7.4 | 9.2 |
| 24 | C | 34.3 → 25.7 | 3.4 → 4.4–4.5 | 13.5–13.7 |
| 32 | F | 36.0 → 27.0 | 3.3 → 4.3 | 15.0 |
| 32 | C | 48.7 → 36.6 | 2.4 → 3.2 | 18.9 |

- Release is **1.33–1.36x** faster than debug in physics, 1.07–1.15x in rendering script, and no faster in the render server.
- **16 jellies does not hold 60 FPS** in release: settled about 55–63 at full speed, dragging about 29; about 7–9 once capped.
- Invalidation doubles FPS only for a settled 16 pile at full speed. It does nothing while dragging.
- **Physics speed-up needed** (release): 1.8x (F) and 4.3x (C) for 16 moving jellies at 60 FPS with today's renderer; 6.1–6.6x capped for the audit's targets. At 24 and 32, rendering must get cheaper too.
- A native physics **benchmark** is now justified. Adopting Rust is not decided.

**CPU cap.** About 7 minutes into each round of continuous testing, identical work became about 1.36x slower. The phone's log showed Samsung's device health service limiting cores 4–7 to 1,766,400 kHz (of 2.4 GHz). Android thermal status stayed 0 and the battery at or below 35.2 °C. The log covers only the end of the second round; earlier onsets are inferred from timing and ratio. Whether normal play triggers it is unknown.

**Gaps:** 24 jellies at full speed (both builds) and 32 debug rendering at full speed were not measured. All runs charged over USB. Release has been profiled but not playtested.

## Next step (needs approval)
Report §12, in order:
1. **Native kernel benchmark** on the M52, outside the game: edges, area and projection, then recovery and the pair pass. Compare with report appendix T4, run at least 10 minutes, log the CPU limit. Needs native-code approval (CLAUDE.md) and an Android NDK (none found on 2026-11-28).
2. **Sustained-play check** (about 30 min of phone time): a load that holds 60 FPS, logging the CPU limit, charging and on battery.
3. Optional gap fill (about 10 min, after 30 idle minutes).

## Not verified (needs the owner)
1. Hands-on playtest on desktop and phone, including whether any redraw lag is visible at 0.05.
2. Screen-lock test: lock the phone with the game open, unlock, check the jellies draw correctly.
- Web and iOS are untested.
- Seen, not investigated: after the profiler's scripted drag at 16 jellies, the screenshot shows a visibly tangled jelly (`logs\smoke\01_release_16_physics.png` in the profiling folder).

## Last test results (2026-11-26, desktop; not re-run since)
- `run_render_invalidation_tests.gd` 108/108 in 3 runs; `run_tests.gd` 43/43; collision suite full and quick pass; pixel test passes at 1x and 2.25x (details in SESSION-005 §11).

## Decisions needed from the owner
1. Review the profiling report; approve or refuse the next step.
2. From audit §13: are 24 or 32 jellies real requirements (the game caps at 16)? Device floor and frame rate; plan for the capped CPU speed (the report recommends it)? Approve or refuse GDExtension and Rust; is Web a first-release platform; bit-identical results or same feel; may particle count or iterations change; slow motion or low frame rate under overload.
3. Is rendering work scheduled alongside physics?
4. Accept or change epsilon 0.05, and approve the renderer code.
5. What to commit (SESSION-004, SESSION-005, the three architecture reports; whether to include the untracked `export_presets.cfg`, `session-info.md` and `images/*`).
6. Optional: add a SESSION-006 report and update `BASELINE-STATUS.md`.
7. Optional: fix stale `README.md` statements (deep penetration "isn't pushed out", mobile performance "hasn't been measured", rendering described without invalidation, full collision suite "~7 min", incomplete test list).
8. Still open from earlier sessions: copying the final pixel logs into `reports/SESSION-005-data/`; touch controls and tall-phone arena; face orientation and feel defaults; Milestone 2 scope; the borderline speed check in `run_collision_tests.gd` test 5; panel UI for recovery/edge-skin settings; remaining SESSION-004 recommendations.

## Phone and files
- Installed on the M52 (checked 2026-11-30): `com.jellypop.game`, `com.jellypop.profile` (both SESSION-005 debug builds), and `com.jellypop.perfdbg`, `com.jellypop.perfrel` (profiling; safe to uninstall). "Stay awake" is restored to 0.
- **Profiling folder** `E:\dev\projects\jellypop-profiling\` (outside the repo, not under git): `project\` scratch copy, `apk\`, `logs\` (raw evidence), `tools\`. The previous handover is saved in `logs\handover_backup\`.
- To rerun, from `tools\`: `python -I run_matrix.py 118366e0a11a <new_session> release:16:physics release:16:render ...`, then `parse_results.py smoke round1 round2 ...`. The phone must be unlocked and untouched, with "stay awake while charging" on for the run. The runner **does not record the CPU limit**; add that before reusing it.
- `export_presets.cfg` in the repo is at Godot defaults. Before exporting from the repo set: package `com.jellypop.game`, name `JellyPop`, version 0.1.0, exclude filter `tests/*, docs/*, images/*, build/*`, export path `build/jellypop-debug.apk`.
- Toolchain, checked 2026-11-28: rustc/cargo 1.95.0 with only the Windows MSVC target; no Android NDK folder, `cargo-ndk` or `emcc` found.
- Older temporary files (removable by a reboot or cleanup) under `<scratchpad>\`: `audit\`, `verify\` (audit and verification scripts and outputs), `s7\` (SESSION-005 logs and pixel images).

## Gotchas
- **Godot path:** `E:\Godot_v4.7.2-stable_win64.exe` is a folder; the CLI is the `..._console.exe` inside it.
- **Phone timing:** compare runs only in the same CPU state. Read `/sys/devices/system/cpu/cpufreq/policy4/scaling_max_freq`, or search logcat for `limitCPUFreq`, before `logcat -c` clears it. Repeat in reverse order.
- **Android launch:** the exported activity strips command-line extras; the profiling build selects a case by digit key.
- **FPS under catch-up** (8 ticks per frame) does not predict a 60 FPS game; render-server time includes VSync waiting.
- **Line endings:** the repo is LF.
- **GDScript typing in loops:** untyped `for count in [..]` makes `var x := ...` fail to infer; use `for count: int in [...]`.
- **Packed arrays:** physics hot loops rely on shared storage (never `duplicate()` there); the renderer snapshot must `duplicate()`.
- **Physics behaviour to preserve:** contacts depend on body order; AABBs are not refreshed during a substep's contact pass; several stiffness and clamp values act per substep (audit §2.3).
- **Exactness traps for planned fixes:** keep `is_finite` before the polygon test (`Rect2.has_point` accepts NaN); `tests/phase_profiler.gd` copies `step()` and needs the same change.
- **New draw inputs:** anything new that `_draw()` reads must be compared in `_needs_redraw()` or call `invalidate()`.
- **Private names in tests:** the snapshot-timing check reads the renderer's `_drawn_*` and `_dirty`; renaming them breaks it.
- **Pixel tests:** run with `--fixed-fps 60`; compare integer channel values. The pixel script's `original=` option needs the renderer from `6aba44a` (`git show 6aba44a:scripts/rendering/jelly_renderer.gd`).
- **Durations (desktop):** full collision suite about 9 min, quick 100 s; pixel test about 3 min at 1x and 11 min at 2.25x.
- **Docs:** old reports are append-only; add dated corrections.

---
**Redaction (2026-12-02):** this is the handover of 2026-11-30, kept as written except that the local temporary folder in "Phone and files" (it contained a Windows user name) is replaced by `<scratchpad>`. Those scratch files are not part of the repository.
