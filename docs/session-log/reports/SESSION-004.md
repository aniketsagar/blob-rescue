# SESSION-004: Performance profiling and diagnosis (desktop and Samsung Galaxy M52)

> **Status: diagnosis only.** No game code, physics parameter or rendering code was changed, nothing was optimized and nothing is committed. Only profiling tools were added (`tests/`). Desktop and Android numbers are kept apart throughout: **Desktop** = Windows 11, RTX 3070 (headless or windowed, uncapped). **Android** = Samsung Galaxy M52 5G (SM-M526B, Adreno 642L, 1080x2400, 120 Hz), debug APK. Evidence tags: **[V]** measured this session (raw output in `SESSION-004-data/`), **[R]** reported earlier, **[A]** assumption or interpretation.

## 1. Session Metadata
- Session: 004
- Date: 2026-11-24
- Objective: find the performance bottleneck behind the owner's phone observations (5 jellies 120 FPS, 10 jellies 55-58 FPS, 11+ below 60 with lag, still slow when settled, sluggish dragging at 11+).
- Starting branch / commit: `main` / `6aba44a` (uncommitted: `project.godot` +1 line, `HANDOVER.md`, untracked `export_presets.cfg`, `images/*` imports)
- Ending commit: not committed.

## 2. Objective and Scope
- Intended outcome: bottleneck ranking with evidence, per-component timings, scaling with jelly count, settled vs active, ranked recommendations, and a verdict on a native (Rust) physics core.
- Acceptance criteria: settled scenes at 4, 8, 10, 12, 16 jellies; active dragging separately; physics separated from rendering; overlay on vs off; unexpected work when settled; means and worst cases, not just FPS; real-device numbers kept distinct from desktop.
- Explicitly out of scope (owner): optimizing or refactoring anything, changing physics parameters or quality, a Rust port, commits. Instrumentation was proposed first and approved by the owner.

## 3. Initial State
- Owner's phone observations (the problem statement): 5 jellies 120 FPS; 6-7 80-100; 8 about 80; 9 about 70; 10 55-58; 11+ below 60 with significant lag; still degraded when settled; dragging sluggish at 11+.
- Existing tools: `tests/profile_physics.gd` (whole-tick cost only). The real `SoftBodyWorld.step()` reports a single total (`last_step_usec`).
- Physics tick is the default 60 Hz with 4 substeps x 6 iterations and 20 particles per jelly. `JellyRenderer._process` calls `queue_redraw()` unconditionally every rendered frame. The debug overlay is hidden by default (`scenes/main/jelly_lab.tscn`).

## 4. Implementation Summary (profiling instrumentation only)
New files, all in `tests/`, none used by the game:
- `phase_profiler.gd` (`PhaseProfiler`): a timed replica of `SoftBodyWorld.step()` (same calls, same order) with 14 phase timers, plus `stats()` and a timer-overhead calibration.
- `profile_step_phases.gd`: headless per-phase breakdown at 4/8/10/12/16 jellies, settled and dragging, mean/p95/p99/max, with a control world driven by the real `world.step()`.
- `profile_render.gd`: windowed (GPU) frame-time profile of the real Jelly Lab scene by differential measurement (physics running or paused, jellies shown or hidden, overlay on or off), split into script time (`process_frame` to `frame_pre_draw`) and render-server time (`frame_pre_draw` to `frame_post_draw`).
- `device_profile.gd` / `device_profile.tscn`: the same measurements as one scripted run for a device, writing to logcat, `user://device_profile.txt` and the screen.

No production file was modified. The profiling APK was built from a **throwaway copy of the project** (scratchpad) whose only difference from the working tree is `run/main_scene="res://tests/device_profile.tscn"` (verified with `diff`), with package `com.jellypop.profile` so it installs beside JellyPop. The working tree's `project.godot` and `export_presets.cfg` were not touched.

## 5. Methodology and caveats
- Timer overhead: 0.039 us per `Time.get_ticks_usec()` call on the desktop, 0.099 us on the phone. Not subtracted; negligible against phases of 3 us and up [V].
- Replica vs real step: the replica's mean tick is within 1-2% of a control world run on `world.step()` in the same run (e.g. 4661 vs 4599 us at 8 jellies, 9086 vs 8994 us at 16) [V]. A 2-ms-or-more difference was not observed.
- Pile layout and schedule: the layout of `tests/profile_physics.gd` (staggered rows of 3), 480 settle ticks, then 300 measured ticks; "dragging" pulls the bottom jelly with the same pointer script as `profile_physics.gd`.
- **VSync could not be disabled on Android.** The device log reports "vsync mode before 1, requested DISABLED, after 1". Android frame rates are capped at 120 Hz and the render-server time includes waiting for vsync (the "jellies hidden" case shows 6.7 ms of render-server time for an empty scene). Android script time, physics time and ticks per frame are not affected. Treat Android render-server numbers as an upper bound, not as pure render cost.
- Desktop run-to-run noise is visible: 16 jellies, physics running, overlay off, was 15.8 ms per frame in one windowed run and 18.6 ms in another. Headless p95 and max figures include OS noise (e.g. a single 17.1 ms tick at 10 settled jellies). Single machine, single phone, single run per Android case (300 frames or ticks each).

## 6. Results

### 6.1 Desktop: physics, whole tick (headless, `profile_step_phases.gd`, microseconds)
| Jellies | Settled mean | p95 | max | Dragging mean | p95 | max |
|---|---|---|---|---|---|---|
| 4 | 1695 | 1761 | 2585 | 1997 | 2863 | 2986 |
| 8 | 4661 | 6112 | 7530 | 4186 | 5798 | 6486 |
| 10 | 5507 | 7762 | 17081 | 5497 | 7825 | 9733 |
| 12 | 6580 | 9579 | 10239 | 6547 | 10104 | 11125 |
| 16 | 9086 | 13097 | 13628 | 9610 | 13082 | 17979 |

### 6.2 Desktop: physics, per phase (settled mean, microseconds)
| Phase | 4 | 8 | 10 | 12 | 16 | share at 16 |
|---|---|---|---|---|---|---|
| area constraint | 510 | 1160 | 1371 | 1576 | 2094 | 23.0% |
| edge constraints | 454 | 1058 | 1212 | 1423 | 1895 | 20.9% |
| penetration recovery | 30 | 450 | 585 | 797 | 1231 | 13.5% |
| pair pass (cull + contacts) | 20 | 448 | 597 | 784 | 1214 | 13.4% |
| boundary projection (per iteration) | 219 | 483 | 560 | 644 | 856 | 9.4% |
| shape matching (weak) | 113 | 263 | 301 | 347 | 463 | 5.1% |
| bending (weak) | 80 | 193 | 216 | 249 | 334 | 3.7% |
| integrate | 71 | 168 | 189 | 218 | 291 | 3.2% |
| bounds response | 76 | 154 | 169 | 192 | 249 | 2.7% |
| boundary projection (after contacts) | 33 | 78 | 90 | 104 | 139 | 1.5% |
| finite check + derived | 32 | 74 | 84 | 97 | 130 | 1.4% |
| update_bounds | 19 | 44 | 49 | 57 | 74 | 0.8% |
| grab | 7 | 11 | 9 | 9 | 10 | 0.1% |
| edge-skin resolve | 3 | 6 | 5 | 4 | 4 | 0.0% |

Edges + area + boundary projection (iteration) are 70% of the tick at 4 jellies and 53% at 16. The contact system (pair pass, recovery, edge-skin, projection after contacts, update_bounds) grows from 6% at 4 jellies to 29% at 16. Pair tests per substep go 6, 28, 45, 66, 120 for 4, 8, 10, 12, 16 jellies (n(n-1)/2). Dragging adds 0.06-0.10 ms for the grab and occasional edge-skin spikes; otherwise the phase mix is the same. Object count and static memory did not grow during any run [V].

### 6.3 Desktop: rendering, per frame (windowed, VSync off, `profile_render.gd`; physics paused, overlay off; ms)
| Jellies | frame mean | script (`_process`+`_draw`) mean / p95 / max | render-server mean | draw calls |
|---|---|---|---|---|
| 0 (jellies hidden: arena + HUD floor) | 0.44-0.58 | 0.03-0.04 | 0.39-0.53 | 19 |
| 4 | 3.33 | 1.93 / 2.88 / 4.27 | 1.32 | 131 |
| 8 | 3.58 | 2.54 / 2.81 / 3.12 | 1.02 | 242 |
| 10 | 4.44 | 3.21 / 3.58 / 4.05 | 1.20 | 298 |
| 12 | 5.27 | 3.83 / 4.21 / 4.64 | 1.41 | 355 |
| 16 | 7.70 | 5.61 / 6.54 / 7.67 | 2.04 | 467 |

About 28 draw calls per jelly, redrawn every rendered frame whether or not the jelly moved (the paused rows redraw as much as running rows). Debug overlay on (paused): 16 jellies 22.84 ms per frame, 1692 draw calls, 3327 objects; 4 jellies 7.23 ms. The overlay makes a frame about 3x as expensive and is hidden by default.

### 6.4 Desktop: the combined model
For a CPU-bound loop, FPS is about (1000 - 60 x physics_ms) / (script_ms + render_server_ms). Against measured uncapped FPS with physics running and overlay off [V, `profile_render.gd` run 2]:

| Jellies | physics ms/tick | script + RS ms/frame | predicted FPS | measured FPS |
|---|---|---|---|---|
| 10 | 5.12 | 4.56 | 152 | 151 |
| 12 | 6.19 | 5.58 | 113 | 112 |
| 16 | 8.55 | 7.63 | 64 | 63 |

### 6.5 Android (Galaxy M52): the game as played (physics running, overlay off)
| Jellies | FPS | frame ms mean / p95 / max | physics tick ms mean / p95 / max | ticks per frame mean / max | script ms mean | RS ms mean |
|---|---|---|---|---|---|---|
| 4 | 120.0 | 8.33 / 13.41 / 18.79 | 3.65 / 5.11 / 6.74 | 0.50 / 1 | 2.68 | 3.20 |
| 8 | 80.5 | 12.43 / 14.85 / 18.04 | 7.35 / 7.44 / 8.30 | 0.75 / 1 | 4.15 | 2.19 |
| 10 | 50.7 | 19.73 / 27.89 / 28.80 | 9.37 / 9.54 / 9.71 | 1.18 / 2 | 5.42 | 2.62 |
| 12 | 30.7 | 32.53 / 33.74 / 36.02 | 11.41 / 11.62 / 11.91 | 1.95 / 2 | 6.44 | 2.96 |
| 16 | 6.9 | 144.37 / 145.86 / 149.50 | 15.80 / 15.94 / 16.31 | 8.00 / 8 | 8.75 | 7.37 |

Overlay ON (running): 86.0, 30.1, 18.5, 9.3, 5.8 FPS at 4, 8, 10, 12, 16 jellies.
Render only (physics paused, overlay off): FPS 120.4, 120.9, 110.5, 92.7, 71.4; script ms 3.56, 4.64, 5.80, 7.04, 9.59. With the overlay on (paused) script ms is 6.04, 13.72, 18.13, 23.38, 33.01. With jellies hidden, script ms is about 0.35 at every count.
Static memory rose from 73.4 MB to 77.0 MB (4 to 16 jellies), objects 1581 to 1687; no growth within a case [V].

### 6.6 Android: physics only, settled vs dragging (ms per tick, 300 ticks)
| Jellies | Settled mean | p95 | max | Dragging mean | p95 | max |
|---|---|---|---|---|---|---|
| 4 | 3.04 | 3.17 | 9.71 | 3.26 | 3.43 | 3.71 |
| 8 | 7.82 | 8.16 | 43.33 | 7.23 | 8.06 | 25.99 |
| 10 | 9.87 | 11.39 | 55.57 | 10.78 | 13.86 | 76.06 |
| 12 | 11.62 | 11.93 | 17.66 | 11.24 | 13.30 | 14.02 |
| 16 | 16.19 | 16.67 | 21.68 | 15.94 | 18.23 | 19.15 |

Phase mix at 16 jellies settled (microseconds): area 3649 (23%), edges 3394 (21%), pair pass 2357 (15%), penetration recovery 2290 (14%), projection per iteration 1439 (9%), shape matching 765 (5%), bending 570 (4%), integrate 507 (3%), bounds response 408 (3%). This matches the desktop mix; all counts are in `SESSION-004-data/android_m52_device_profile.txt`.

### 6.7 Desktop vs Android ratio
Physics tick (settled, `device_profile` D case, same code on both): 1.77x, 1.99x, 1.95x, 1.89x, 1.89x slower on the phone at 4, 8, 10, 12, 16 jellies. Render script per frame (paused, overlay off): about 1.8x. [V]

### 6.8 Android: fit of the combined model
Using the Android "as played" rows (physics ms, script + RS ms) in the model of 6.4:

| Jellies | predicted FPS | measured FPS | owner's observation |
|---|---|---|---|
| 8 | 88 | 80.5 | about 80 |
| 10 | 54.5 | 50.7 | 55-58 |
| 12 | 33.5 | 30.7 | below 60, lagging |
| 4 | 133 (display cap 120) | 120.0 | 120 at 5 |

[V] for the measured column; the model agreement is an observation, not a proof. The RS term includes vsync waits (section 5), so the fit is approximate.

## 7. Findings
1. **Per-frame cost is physics plus render, and together they exceed one 16.7 ms frame at about 10 jellies.** At 10 jellies on the phone: about 9.4 ms of physics plus about 8.0 ms of script and render-server time = 17.4 ms against a 16.7 ms budget. This reproduces the owner's 55-58 FPS. About 9 jellies fit at 60 FPS [V measurement, A for the exact threshold].
2. **Rendering is a co-bottleneck, not a side issue.** Each jelly rebuilds its hull, spline, fill (about 100 per-vertex `Color` operations) and issues about 28 draw calls every frame; this costs about 0.55 ms per jelly per frame on the phone (9.6 ms of script at 16 jellies) and 0.35 ms on the desktop. On a 120 Hz display the same physics state is drawn up to twice per tick.
3. **Physics scales linearly (about 0.5 ms per jelly on desktop, about 1.0 ms on the phone) plus a contact term that grows faster** (pair pass + recovery: 50 us at 4 jellies to 2.4 ms at 16 on desktop; 4.6 ms at 16 on the phone).
4. **At 16 jellies the physics tick alone is 97% of a frame on the phone** (16.2 ms mean, p95 16.7, max 21.7), so Godot runs its maximum 8 catch-up ticks per frame and the game drops to 6.9 FPS. At 12 jellies it already runs 1.95 ticks per frame.
5. **Settled costs the same as active.** Settled and dragging tick times are within noise at every count on both platforms (e.g. phone 16 jellies: 16.19 vs 15.94 ms). Reason, from the code: `SoftBodyWorld.step()` has no sleeping or early exit, so a settled pile still runs the full 4 x 6 solve every tick, and `JellyRenderer._process` calls `queue_redraw()` every frame regardless of motion. This is the "still slow after settling" behaviour [V timings, V code].
6. **Unexpected work when settled (the unneeded part of it):**
   - Penetration recovery costs 13.5% of the tick at 16 jellies (desktop) with zero particles embedded. For every particle inside an overlapping AABB it calls the native `Geometry2D.is_point_in_polygon`, which triangulates on each call (`collision_solver.gd`, `recover_embedded`). That it allocates is [A, not measured].
   - Boundary projection runs once per iteration per body (6 per substep, 24 per tick) and costs 9.4% of the tick, although settled jellies inside the walls are not changed by it [A, no-op property not measured].
   - Every jelly is rebuilt and redrawn every frame.
7. **The debug overlay is expensive but hidden by default.** On the phone at 10 jellies it takes FPS from 50.7 to 18.5. It only matters if it was on during the owner's phone test (unknown).
8. **Hitches exist but their cause is unknown.** Single settled ticks of 43 ms (8 jellies), 56 ms (10) and 76 ms (10, dragging) occurred on the phone in 300-tick samples, against p95 values of 8-14 ms. Not diagnosed [A: thermal, scheduler or GC].
9. **No memory growth** on either platform within a case; no allocation problem was visible at the level measured. GC pauses were not measured directly.

## 8. Bottleneck ranking
1. Combined per-frame cost of GDScript physics plus per-frame GDScript rendering against a 16.7 ms frame (finding 1).
2. Constraint iteration loops: edges + area + boundary projection, 53-70% of the physics tick, linear in jelly count (6.2).
3. Contact system (pair pass + recovery): 29% of the tick at 16 jellies and superlinear (6.2, 6.6).
4. Per-frame redraw of every jelly regardless of motion (finding 2, finding 5).
5. Debug overlay (only when enabled).
6. Weak constraints, integrate, bounds response, bookkeeping: about 20% together, no outlier.

## 9. Recommendations (ranked by expected benefit and risk; none implemented)
| # | Change | Expected benefit | Risk |
|---|---|---|---|
| 1 | Skip the hull/spline/fill rebuild and redraw for bodies whose particles did not move since the last draw | Removes the render script cost when settled (about 9.6 ms at 16 jellies on the phone); no effect on the physics tick | Low |
| 2 | Cheap exact early-outs in physics: skip boundary projection when a body's AABB is inside the walls; cheap pre-check before the native point-in-polygon call in `recover_embedded` | About 14-20% of the tick at 16 jellies [A estimate] with identical results | Low |
| 3 | Cache the per-vertex `Color` work and other constants in `JellyRenderer._draw_fill` | Small to medium share of the script render cost | Low |
| 4 | Cap rendering at 60 FPS (`Engine.max_fps`) | Does not raise the jelly count that fits; stops wasted frames at 8-9 jellies where the phone currently varies between 70 and 100 FPS | Low |
| 5 | Sleep settled bodies (skip their solve while at rest) | Largest gain when settled; does not help active scenes | Medium: changes behaviour, needs owner approval |
| 6 | Native physics core | Only item that can bring the 16-jelly active tick well under budget (see 10) | High: scope, build and platform cost |

Correction to the pre-run analysis (given in conversation before the Android run): "redraw only when physics ticked" helps only above 60 FPS; at 60 FPS the render cost per frame is unchanged, so item 1 above is expressed as "skip unchanged bodies" instead.

## 10. Is a Rust (native) physics core justified?
- **Not by this evidence if the target is about 9-10 jellies at 60 FPS.** Items 1-3 are untried, cheap, and should be done first.
- **For 16 jellies, GDScript physics alone consumes 97% of a frame on this phone**, so no tuning of GDScript leaves room for rendering. About 55% of that tick is the tight numeric loops (edges, area, projection) where native code gains the most, and 29% is contacts. A native core is therefore a plausible route to 16 jellies, **not yet proven** (no native prototype was measured, and rendering would not speed up).
- The decision depends on the owner's target jelly count and platforms. Blockers to weigh: `CLAUDE.md` forbids GDExtension without explicit approval, and Web is a target where native extensions are a concern [A, not researched this session].
- Recommendation: do 1-3, re-measure on the phone, then decide with the target jelly count.

## 11. Verification and Testing
| Check | Command / method | Result |
|---|---|---|
| Replica vs real step | `profile_step_phases.gd`, control `world.step()` per case | PASS [V]: within 1-2% in every case |
| Desktop physics breakdown, 4/8/10/12/16, settled and dragging | `--headless --script res://tests/profile_step_phases.gd -- counts=4,8,10,12,16 ticks=300` | PASS [V], `desktop_phase_breakdown_headless.txt` |
| Desktop render frame profile | `--path . --script res://tests/profile_render.gd -- counts=4,8,10,12,16 frames=300` | PASS [V] on the second run, `desktop_render_frames_windowed.txt`. First run: two 16-jelly rows invalid (draw counts stuck at overlay-on values, identical frame times), not reproduced; discarded |
| `device_profile` scene on desktop | `--path . res://tests/device_profile.tscn` | Full 5-count run: **INVALID for render rows at 8-16 jellies** (window stopped drawing after the first count, no `frame_pre_draw`; physics rows valid and agree with the headless run). Re-run with `-- counts=8,16` after adding a guard (reports "INVALID" instead of zeros): valid, `desktop_device_profile_scene_counts_8_16.txt` |
| Profiling APK build and contents | Godot `--export-debug`, `aapt dump badging`, `unzip -l` | PASS [V]: `com.jellypop.profile` 0.1.0-profile, arm64-v8a, debuggable, main scene `res://tests/device_profile.tscn`, includes `device_profile` and `phase_profiler` scripts and all scenes and scripts they reference |
| Android profiling run | install, launch via launcher intent, `adb logcat` plus `run-as ... cat files/device_profile.txt` | PASS [V]: complete, `android_m52_device_profile.txt` (the first two attempts failed on a faulty USB cable; `am start` on `GodotApp` was denied as not exported, launcher intent worked) |
| Collision suite, `run_tests.gd`, editor load | not re-run this session | NOT RUN (no game code changed) |
| Hand playtest on the phone | n/a | NOT RUN |

## 12. Issues and Limitations
- The Android render-server numbers include vsync waits (VSync cannot be disabled on Android), so they are upper bounds.
- One run per Android case; hitches (43-76 ms single ticks) are unexplained; no thermal state was recorded beyond the starting battery temperature (31.8 C at 59%).
- GC and allocation behaviour is inferred (no growth in objects or static memory), not directly measured.
- Not measured: the owner's original overlay state during their phone observations, Web and iOS, jellies with other particle counts, and a native prototype.
- The projected savings in section 9 are estimates [A].
- **Corrections to earlier statements:** (a) `HANDOVER.md` (uncommitted) says the Android APK was "built, NOT yet installed or run"; the owner has since installed and run it, and this session ran a profiling build on the same phone. (b) The desktop-only recommendation "redraw only when physics ticked" was weakened (section 9). (c) The earlier conversation estimate of a 1.7x phone slowdown was close; the measurement is about 1.9x.
- Working-tree changes not made by this report: none beyond the new files below. The device's "stay awake while charging" setting was enabled for the run and restored (`svc power stayon false`). The "JellyPop Profile" app (`com.jellypop.profile`) remains installed on the phone.

## 13. Git Checkpoint
- Branch `main` at `6aba44a`; nothing committed.
- Modified (not by this session): `docs/session-log/HANDOVER.md`, `project.godot` (+1 line `textures/vram_compression/import_etc2_astc=true`; `run/main_scene` unchanged).
- New, untracked, from this session: `tests/phase_profiler.gd` (+`.uid`), `tests/profile_step_phases.gd` (+`.uid`), `tests/profile_render.gd`, `tests/device_profile.gd`, `tests/device_profile.tscn`, `docs/session-log/reports/SESSION-004.md`, `docs/session-log/reports/SESSION-004-data/` (4 raw output files), plus Godot-generated `.uid` files and the owner's existing untracked files (`export_presets.cfg`, `images/*`).
- Not in the repo: `build/jellypop-profile-debug.apk` (git-ignored `build/`), and the scratch project copy.

## 14. Next Steps
1. Owner decision: target jelly count and frame rate on phones (open decision 2), which determines whether a native core is on the table.
2. Next increment (needs approval via INSPECT -> PLAN -> APPROVE): recommendations 1-3 in one small step, with before/after runs of `tests/device_profile.tscn` on the M52, run against the existing collision suite and `run_tests.gd` to show results are unchanged.
3. Optionally decide on sleeping settled bodies (recommendation 5) and a 60 FPS cap (recommendation 4).
4. Keep `tests/device_profile.tscn` for before/after measurement; remember to build the profiling APK from a copy with `run/main_scene` changed, not by editing `project.godot`.

## 15. Session Summary
On the phone, one frame costs the physics tick plus per-frame GDScript rendering, and the two together pass the 16.7 ms budget at about 10 jellies; at 16 jellies the physics tick alone is 97% of a frame and the game falls into catch-up (6.9 FPS). A simple model fitted on desktop data predicts the phone's FPS at 8, 10 and 12 jellies within about 10%. Settled scenes cost the same as active ones because nothing sleeps and every jelly is redrawn every frame; penetration recovery and boundary projection do notable work with nothing to fix. Cheap exact savings exist in rendering and physics; a native core would only become necessary for a 16-jelly active target, and nothing was optimized or committed this session.
