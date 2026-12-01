# SESSION-005: Jelly rendering invalidation

## 1. Session Metadata
- Session: 005
- Date: 2026-11-24 (inspect, plan, Step 0 probe) to 2026-11-26 (implementation, tests, profiling). Started by resuming after a power cut; interrupted once by a PC shutdown during profiling.
- Objective: stop rebuilding and redrawing jellies whose visual state has not changed.
- Starting branch / commit: `main` / `6aba44a`
- Ending commit: not committed

## 2. Objective and Scope
- Intended outcome: SESSION-004 recommendation 1 (skip unchanged jellies), with a rollback switch.
- Approved decisions: renderer-side invalidation; fixed internal epsilon 0.05 px (not exported); `invalidation_enabled` switch that preserves the old path; draw and skip counters.
- Out of scope: physics, collisions, solver, sleeping, native code, debug overlay, interpolation, commits.

## 3. Initial State
- `JellyRenderer._process` called `queue_redraw()` every frame for every jelly [V, code].
- No dirty flag or signal from physics. `base_color` is assigned after `_ready`, so it only worked because of the per-frame redraw.
- Uncommitted SESSION-004 work in the tree (left as it was).

### Step 0 probe (2026-11-24, desktop, headless, 600 settle ticks)
| Jellies | Max px/tick | Mean px/tick | Simulated redraw share at eps 0.01 / 0.05 / 0.1 / 0.25 |
|---|---|---|---|
| 1 | 0.025 | 0.0021 | 24% / 5.1% / 2.5% / 0.9% |
| 2 | 0.027 | 0.0026 | 30% / 6.5% / 3.2% / 1.1% |
| 4 | 0.013 | 0.0013 | 14% / 2.6% / 1.2% / 0.4% |
| 8 | 0.0315 | 0.0059 | 59% / 13.9% / 5.4% / 0.5% |
| 16 | 0.0327 | 0.0042 | 51% / 6.3% / 0.8% / 0.0% |

Piles of 8 and 16 jellies keep a bounded jitter of about 0.025-0.03 px per tick for the full 120 s measured, so exact comparison would skip nothing. Probe scripts were not added to the repo.

## 4. Implementation Summary
- **`scripts/rendering/jelly_renderer.gd`** (only game file changed):
  - `invalidation_enabled` (exported, default true), `REDRAW_EPSILON = 0.05`, `redraw_epsilon` (plain var, changed only by tests), `draw_count`, `skip_count`.
  - `_needs_redraw()` compares live state with the state consumed by the last `_draw()`: particle positions (epsilon), centroid and AABB corners (epsilon), rotation (2 × epsilon / radius), and exact comparison of particle count, particle radius, winding sign, `params.radius` and blink value.
  - `_store_drawn_state()` runs inside `_draw()` and copies the positions with `duplicate()` (a plain assignment would share storage).
  - `invalidate()` sets a dirty flag that only `_draw()` clears. Called by setters on `body` and all appearance exports, and on application resume / focus-in.
  - Hidden jellies are not requested to redraw; Godot redraws them when shown.
- `JellyController` needed no change (confirmed by tests).
- New tests: `tests/run_render_invalidation_tests.gd` (headless), `tests/run_render_pixel_tests.gd` (windowed), `tests/profile_invalidation.gd/.tscn` (before/after profiler for desktop and Android).

### Deviations from the plan
- A new profiler was written instead of editing the uncommitted `profile_render.gd` and `device_profile.gd`. It uses the same frame split as SESSION-004, runs unchanged against the old renderer, and starts every case from the same saved particle state.
- No visibility-notification handler: Godot redraws a node when it is shown or re-enters the tree [V, probe on desktop].
- Derived values (centroid, AABB, rotation) are compared too, because `update_derived()` can run separately from position writes.

## 5. Architectural Decisions
### D-005-1: Compare against the drawn state in the renderer
- Reasoning: no physics change; staleness is bounded by the epsilon because drift accumulates against the last drawn state.
- Alternative: a version counter on `SoftBody2D`. Rejected: touches physics and every writer would have to bump it.
- Trade-off: about 0.9 µs per moving jelly per frame on the desktop [V, microbenchmark: 0.51 µs early-exit check + 0.40 µs snapshot; full unchanged check 1.43 µs].
- Future: any new input to `_draw()` (selection, merge effects) must be compared in `_needs_redraw()` or call `invalidate()`.

## 6. Verification and Testing
| Check | Command / method | Result | Evidence |
|---|---|---|---|
| Invalidation tests | `--headless --script res://tests/run_render_invalidation_tests.gd` | PASS [V], 99/99; same numbers in 3 consecutive runs and again after the shutdown | `SESSION-005-data/headless_invalidation_tests.txt` |
| Mutation check of those tests (scratch copies) | 5 deliberately broken renderers | PARTIAL [V]: 4 detected (aliased snapshot, no colour setter, no blink compare, no derived compare). Snapshot taken early in `_process` was **not** detected: Godot's own redraw on show/re-entry masks it | not stored |
| Pixel comparison, 1× and 2.25× (RTX 3070), 2510 frames, 14 scenarios | `--script res://tests/run_render_pixel_tests.gd -- <dir> scale=… original=<renderer from 6aba44a>` | PASS [V]: epsilon 0 and the original renderer byte-identical to the disabled path on every frame; a stale control was detected | `pixel_compare_scale*.txt` |
| `run_tests.gd` | headless | PASS [V], 43/43 | terminal, 2026-11-26 |
| Collision suite | `run_collision_tests.gd -- quick` | PASS [V]. Full suite NOT RUN | terminal, 2026-11-25 |
| Editor load (scratch copy), main scene headless | `--editor --quit`, `--quit-after 600/300` | PASS [V], no errors | terminal |
| Desktop profile | `profile_invalidation.tscn`, VSync off, uncapped and 60 FPS cap | PASS [V], no invalid rows | `desktop_*.txt` |
| Galaxy M52 profile | same scene, before build and after build | PASS [V] with the caveats in 6.3 | `android_m52_*.txt` |
| Galaxy M52 game check | debug build of the new code, driven by adb taps and swipes, screenshots inspected | PASS [V]: spawn, drag and deformation, release, settling, pause, home and relaunch (same process), notification shade, debug overlay, reset; no script or engine errors in logcat | screenshots not stored |
| Screen-off / lock then resume; hand playtest | n/a | NOT RUN | |
| `profile_step_phases.gd`, `profile_render.gd`, `device_profile.tscn` | n/a | NOT RUN (physics unchanged; replaced by the new profiler) | |

### 6.1 Visual staleness (pixel comparison; channel levels 0-255, against drawing every frame)
| Epsilon | Largest difference 1× / 2.25× | Pixels differing by more than 32 levels in the worst frame (1× / 2.25×) | `_draw` calls (reference 19878) 1× |
|---|---|---|---|
| 0 | 0 / 0 | 0 / 0 | 18924 |
| **0.05 (shipped)** | 24 / 36 | 0 / 0 | 12126 |
| 0.1 | 29 / 35 | 0 / 0 | 10621 |
| 0.25 | 44 / 45 | 112 / 584 | 8729 |

"Worst frame" is the frame with the highest RMS difference. No human visual judgement was made beyond inspecting still images.

### 6.2 Desktop, 60 FPS cap: renderer script ms per frame, lowest of two alternating passes
| Jellies | Settled: original → new | Dragging: original → new | Paused: original → new | Share of draws skipped, settled |
|---|---|---|---|---|
| 4 | 1.53 → 0.44 | 1.58 → 1.58 | 1.48 → 0.18 | 86% |
| 8 | 2.75 → 0.91 | 2.80 → 2.85 | 2.69 → 0.30 | 80% |
| 10 | 3.47 → 1.47 | 3.50 → 3.30 | 3.43 → 0.35 | 66% |
| 12 | 4.14 → 0.57 | 4.22 → 4.17 | 4.10 → 0.35 | 92% |
| 16 | 5.71 → 1.41 | 5.85 → 5.57 | 5.69 → 0.42 | 80% |

- Dragging disturbs the whole pile: under 1% of draws are skipped at 60 Hz and there is no gain.
- Disabled path against the original: between -6% and +12% on script time. Identical original code varied by up to about 25% between passes, so this is treated as noise.
- Physics tick: within about 3%.
- Render-server time: up to 0.33 ms higher with the new build at 4-12 jellies (in both the off and on paths), about 0.1 ms lower at 16. Settled values overlap between passes at 10 and above, not at 4 and 8. Cause not established.
- Uncapped (several hundred FPS, so most frames have no physics tick) the skip rate is higher; those numbers overstate the benefit for a 60 Hz display.

### 6.3 Galaxy M52 (120 Hz, VSync cannot be disabled), same run, invalidation off → on, lowest-script run of two
| Jellies | Settled FPS | Settled script ms | Dragging FPS | Dragging script ms | Paused script ms |
|---|---|---|---|---|---|
| 4 | 119.7 → 120.5 (capped) | 2.39 → 0.55 | 120.4 → 120.4 | 2.33 → 1.45 | 2.25 → 0.28 |
| 8 | 85.0 → 120.9 (capped) | 3.99 → 1.02 | 87.2 → 111.4 | 4.15 → 2.51 | 4.28 → 0.65 |
| 10 | 52.4 → 91.6 | 5.16 → 1.76 | 54.6 → 53.6 | 5.27 → 5.33 | 5.26 → 0.78 |
| 12 | 32.1 → 77.0 | 6.35 → 0.86 | 34.0 → 33.5 | 6.33 → 6.41 | 6.33 → 0.87 |
| 16 | 7.2 → 7.5 | 8.27 → 3.56 | 7.3 → 7.3 | 8.37 → 8.50 | 8.32 → 0.98 |

- Share of draws skipped: settled 89 / 86 / 72 / 92 / 64%; dragging 48 / 45 / 0.1 / 0.4 / 0.1% (4 / 8 / 10 / 12 / 16 jellies).
- The second repetition was lower in one case: 10 jellies settled, on, 75.7 FPS.
- Dragging at 4 and 8 jellies gains because on a 120 Hz display many frames have no new physics tick.
- Physics tick: within 2% between off and on, except 8 settled (7.32 → 7.62 ms, +4%, cause not established).
- 16 jellies stays unplayable: the physics tick alone fills the frame (about 7.8 ticks per frame).
- **Caveats:** the "before" build ran on USB power; USB disconnected about 15 s into the "after" run, which then finished on its own. The before build also varied a lot at 12 jellies between repetitions (19.6 and 7.5 FPS settled) and differs from the after build's "off" path at 12 (19.6 vs 32.1 FPS). For these reasons the table compares off and on within one run. Elsewhere the "off" path is within about 6% of the before build's script time.
- Render-server time includes VSync waiting, so it rises where the frame rate reaches the cap. It is not a cost measure in those rows.

### 6.4 Success criteria from the plan
| Criterion | Result |
|---|---|
| Images match the draw-every-frame render | Exact at epsilon 0. At 0.05, sub-pixel differences as in 6.1 |
| Settled piles stop drawing | PARTIAL: paused 95-97% skipped; running settled piles skip 64-92%, because of the residual jitter and creeping bodies |
| Render script time no worse anywhere, better when settled at 8+ | Met within measurement noise |
| Physics unchanged | Met: no physics file changed; tests pass; tick within noise apart from the one +4% row |

## 7. Issues and Limitations
- Found and fixed during testing (both were test errors, not renderer errors): a "changed" colour equal to the current one; assuming a flung jelly settles within 8 s (it slides about 330 px and stays above 0.05 px per tick for roughly 8-12 s).
- With invalidation disabled, setting an appearance property can cause one extra `_draw` in that frame (19878 against 19870 draws in the pixel test; identical pixels).
- The settled skip share is lower than the Step 0 estimate (86-97%), which used a longer settle and a different measure.
- Only one phone run per build. Web and iOS untested.
- Observation, unchanged by this work: the eyes have a soft dark halo in both the old and new renderer (byte-identical output). A likely cause is anti-aliased circles drawn with a scaled transform [A].
- The new test scripts have no `.uid` files yet; the editor will create them.
- Phone state: `com.jellypop.game` was replaced (0.1.0 → debug 0.1.0-inval) and `com.jellypop.profile` (0.1.0-profile → 0.1.0-inval-after). "Stay awake" was enabled for the runs and restored to 0. APKs were built from scratch copies; the repo's `export_presets.cfg` and `project.godot` were not touched by this session.
- Corrections to earlier reports: none.

## 8. Git Checkpoint
- Branch `main` at `6aba44a`; nothing committed.
- This session: modified `scripts/rendering/jelly_renderer.gd`, `docs/architecture/soft-body-architecture.md`, `docs/session-log/BASELINE-STATUS.md` (and `HANDOVER.md` on 2026-11-24); new `tests/profile_invalidation.gd`, `tests/profile_invalidation.tscn`, `tests/run_render_invalidation_tests.gd`, `tests/run_render_pixel_tests.gd`, `docs/session-log/reports/SESSION-005.md`, `SESSION-005-data/`.
- Earlier uncommitted work kept: `project.godot`, SESSION-004 report, data and profiling scripts, `export_presets.cfg`, `images/*`. `session-info.md` appeared on 2026-11-25 and was not created or edited by this session.

## 9. Next Steps
1. Owner review of the change and of epsilon 0.05. In the pixel test, 0.1 made about 12% fewer `_draw` calls than 0.05 with a similar largest difference at 2.25×, but many more pixels differed by over 8 levels in its worst frame (665 against 41 at 1×, 3140 against 248 at 2.25×). 0.25 was clearly further off.
2. Hand playtest on the phone.
3. Commit when asked.
4. For active scenes the remaining costs are physics and drawing moving jellies: SESSION-004 recommendations 2, 3 and 5, and the open target-jelly-count decision.

## 10. Session Summary
`JellyRenderer` now redraws a jelly only when something it draws has changed beyond 0.05 px, with a switch that restores the old behaviour. Settled and paused scenes spend much less renderer script time on desktop and the Galaxy M52 (for example 10 settled jellies on the phone: 52 to 92 FPS). Scenes where the whole pile moves gain nothing, and 16 jellies remain limited by physics. Nothing was committed.

## 11. Revision History and Corrections

**Correction (SESSION-005 verification review, 2026-11-26).** Sections 1-10 are unchanged. Where they disagree with this note, this note is right. No renderer, physics or gameplay code changed in this review.

### 11.1 Pixel comparison (corrects §6.1 and §9.1)
- §6.1 puts two different measurements side by side. "Largest difference" covers **all frames**. "Pixels differing by more than 32 levels in the worst frame" covers **one frame**, the one with the highest RMS difference, which need not hold the largest difference. At epsilon 0.05 and 2.25×, the 36 is in another frame.
- The published pixel counts were also too high. The test compared floating-point differences, so many pixels differing by exactly 8 or 32 levels counted as "more than". Below, the original run's saved highest-RMS frames are recounted with integer channel values (the old formula reproduces the published numbers on those frames; the frames are not in the repository):

| Epsilon | >8 levels, 1× (published → correct) | >8 levels, 2.25× | >32 levels, 1× | >32 levels, 2.25× |
|---|---|---|---|---|
| 0.05 | 41 → 20 | 248 → 90 | 0 | 0 |
| 0.1 | 665 → 580 | 3140 → 2655 | 0 | 0 |
| 0.25 | 5476 → 5248 | 27666 → 26683 | 112 → 109 | 584 → 572 |

- Full distribution at epsilon 0.05, against drawing every frame: every pixel of all 2510 frames, 14 scenarios, `--fixed-fps 60`. Counts are pixel-frames (one pixel in one frame). Raw output, which also covers 0.1: `SESSION-005-data/pixel_distribution_scale1.00.txt` and `pixel_distribution_scale2.25.txt`. It came from a one-off analysis script that is not in the repository.

| Channel difference (of 255) | 1× (480×854) | 2.25× (1080×1921) |
|---|---|---|
| 1 | 8,136,694 | 41,059,881 |
| 2-4 | 969,077 | 4,882,388 |
| 5-8 | 53,972 | 268,535 |
| 9-16 | 1,664 | 8,177 |
| 17-24 | 262 | 1,286 |
| 25-32 | 1 | 4 |
| 33 or more | 0 | 1 |
| Total differing (share of compared) | 9,161,670 (0.89%) | 46,220,272 (0.89%) |
| Frames with any difference | 1264 | 1264 |
| **Largest difference** | **25** | **36** |
| Most pixels over 8 levels in one frame | 74 | 361 |

- At 2.25× exactly one pixel in one frame exceeds 32 levels: `slow_drift` frame 47 (frames counted from 0), pixel (633, 1382), reference rgb(65,113,131), variant rgb(86,145,167). At 1× none does.
- Against the original run: the largest difference was 24 at 1× (now 25) and 36 at 2.25× (unchanged); frames with any difference were 1242 and 1230 (now 1264). The likely cause is the fixed timestep changing blink timing [A].
- Epsilon 0.1 against 0.05 (replaces the counts in §9.1), over all frames: pixel-frames over 8 levels 45,550 against 1,927 (1×) and 232,581 against 9,468 (2.25×); most in one frame 590 against 74, and 3,007 against 361. Largest difference 29 against 25 (1×) and 36 against 36 (2.25×). "About 12% fewer `_draw` calls" at 0.1 stands. Epsilon 0.25 was not part of the distribution run; in the test re-run its largest difference was 45 at both scales.
- §6.4 "sub-pixel differences" refers to geometry (at most 0.05 px); colour differences are as above. No person has judged whether they are visible.
- `run_render_pixel_tests.gd` now counts with integer channel values, reports the highest-RMS frame and the first maximum-difference frame separately (with images of both), and lists the number of frames over 32 levels.

### 11.2 Mutation check (corrects §6)
- The explanation for the undetected variant was wrong. That renderer also still stored the snapshot in `_draw()`, which overwrote the early copy, so it differed from the correct one only between the redraw request and the draw, and no test looked there. Godot's redraw on show or tree re-entry was not the cause.
- Added `_test_snapshot_only_advances_in_draw()`, which changes neither visibility nor the tree. Check A (behaviour) changes a particle between the request and the draw. Check B (internal state) calls `_process()` by hand and asserts that the snapshot and the dirty flag have not advanced before `_draw()`. B depends on private names.
- The suite now has 108 checks. `SESSION-005-data/headless_invalidation_tests.txt` is the earlier 99-check output.

| Broken renderer (scratch copy) | Failing checks of 108 |
|---|---|
| Extra snapshot in `_process` | 2 |
| Dirty flag cleared in `_process` | 1 |
| Both | 3 |
| Snapshot moved from `_draw` to `_process` | 15 |
| The 2026-11-25 undetected variant | 3 |
| Aliased snapshot | 20 (plus 9 script errors) |
| No blink comparison | 3 |
| No colour setter | 3 |
| No centroid/AABB/rotation comparison | 1 |

### 11.3 Phone profile (corrects §6.3)
- "The second repetition was lower in one case" is wrong. Repetitions differed in FPS by more than 10% (of the lower value) in 3 of 30 cases in the "after" run (10 jellies settled, on: 91.6 then 75.7; 10 paused, off: 87.9 then 119.2; 12 dragging, on: 33.5 then 28.0) and in 9 of 15 cases in the "before" run (largest: 12 settled 19.6 then 7.5; 12 dragging 18.0 then 7.6).
- "The 'before' build ran on USB power" says more than was recorded. The scripts logged battery level and temperature, not power source or charging state, for either run. What is known: the USB connection was in place for the "before" run and dropped about 15 s into the "after" run; the app finished on its own and the results were pulled afterwards. Compare off and on within the "after" run.
- Screen-off or lock followed by resume, and a hands-on playtest, remain **NOT RUN**. adb-driven taps and swipes are not a hands-on playtest.

### 11.4 Verification re-run (2026-11-26, desktop)
| Check | Result |
|---|---|
| `run_render_invalidation_tests.gd`, 3 runs | PASS [V], 108/108 each |
| The same suite against the 9 broken renderers above | All detected [V] |
| `run_render_pixel_tests.gd` at 1× and 2.25×, `--fixed-fps 60`, original renderer from `6aba44a` | PASS [V]: epsilon 0 and the original identical to the reference on 2510 frames; stale control detected; maxima and counts agree with the distribution files |
| `run_tests.gd` | PASS [V], 43/43 |
| `run_collision_tests.gd -- quick` | PASS [V], 40 check lines |
| `run_collision_tests.gd`, full (NOT RUN in §6) | PASS [V], 95 check lines, 513 s |
| Main scene headless (300 frames); editor load on a scratch copy | PASS [V], no errors |
| Desktop and phone profiling, phone game check | NOT RE-RUN (renderer unchanged) |

Changed in this review: the two `run_render_*` tests, the two distribution files, this section, `BASELINE-STATUS.md`, `HANDOVER.md`, `README.md`, `CLAUDE.md`. Nothing committed.
