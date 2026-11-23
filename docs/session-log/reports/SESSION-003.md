# SESSION-003: Penetration recovery, edge-skin contact and spawn validation

> **Status: implemented and verified by the automated suite; not hand-playtested.** All numbers below are from headless runs on one Windows 11 desktop unless stated. Evidence tags: **[V]** verified in this session (command and output exist), **[A]** assumption or interpretation. Nothing is committed. The merge mechanic was not started.

## 1. Session Metadata
- Session: 003 (work spanned 2026-11-23 and 2026-11-24)
- Objective: stop jellies from ending up tangled/overlapping (drags out of a pile, and spawn-spam as in `images/tangled-1.png`), prove it with tests that fail on the old behaviour, keep cost within budget.
- Starting branch / commit: `main` / `c9e2653`. SESSION-002 (baseline harness, grab limiter) was already in the working tree, uncommitted.
- Ending commit: not committed.

## 2. Objective and Scope (owner's Step 3 instructions)
- Implement penetration recovery (A→B and B→A, exhaustive closest-point-on-segment, inverse-mass and barycentric distribution, configurable cap, no artificial velocity, safeguards for degenerate/non-finite input) and document the `pos`/`prev` sign derivation.
- Implement spawn validation in the gameplay layer (never fall back to an overlapping position; refuse; count attempts and rejections), outside `CollisionSolver`.
- Experiment with collision schedules, measuring the existing one first; keep a costlier schedule only for a meaningful gain.
- Keep existing thresholds, add spawn-spam and geometry edge-case tests; performance within 15% on the 10-jelly workload; report 16 jellies separately.
- Out of scope: merge mechanic, rendering/appearance, spatial grids, sleeping, XPBD, UI for `max_step_factor`, commits.

## 3. Root cause and solution

**Root cause [V].** Jelly-vs-jelly contact was particle-circle against particle-circle, once per substep (`solve_body_pair`). It never asks whether a particle is *inside another jelly's outline*, so once a particle slipped between two particles of a ring, or was spawned inside one, nothing pushed it out; the tangle persisted indefinitely. SESSION-002 showed the grab limiter alone did not help (particles enter at ordinary speeds at contact distance, not by teleporting).

**Solution.**
1. **Penetration recovery** (`CollisionSolver.recover_embedded`): detects particles inside another outline, finds the nearest boundary point over all edges, and moves the particle out and the edge ends back, mass-weighted and momentum-conserving, capped per call, as a pure translation of `pos` and `prev` (no velocity injected), then removes only the approaching normal velocity. Derivation in the function doc comment and `docs/architecture/soft-body-architecture.md`.
2. **Edge-skin contact** (`CollisionSolver.resolve_shell_contacts`): added during this session after the suite exposed a stuck state (two outlines crossing with no particle inside either, never settling).
3. **Spawn validation** (`JellyLab.spawn_random` / `is_spawn_position_valid`): rejects candidates overlapping an existing outline; refuses rather than falling back.
4. **Exact point-in-polygon confirmation** (found during testing, §9): Godot's native `Geometry2D.is_point_in_polygon` reports false positives for non-simple outlines, so inside is confirmed by an even-odd crossing count.

## 4. Implementation Summary

**Files changed (code)**
- `scripts/physics/collision_solver.gd`: `recover_embedded`, `ShellBuffer`, `resolve_shell_contacts`, `SHELL_EDGE_WINDOW`; `solve_body_pair` gained optional `shell`/`gate_sq` parameters (default behaviour unchanged).
- `scripts/physics/soft_body_world.gd`: exports `recovery_cap_factor` (1.0), `contact_passes` (1), `recovery_passes` (2), `shell_target_factor` (1.0), `shell_gate_factor` (0.75); the contact section of `step()`; a private `ShellBuffer`.
- `scripts/gameplay/jelly_lab.gd`: `spawn_random`, `is_spawn_position_valid`, counters `spawn_attempted/accepted/refused_full/refused_no_space/candidates_rejected` (reset by `reset_lab`).
- From SESSION-002 and unchanged here: `grab_constraint.gd` (limiter), one call in `soft_body_world.gd`.

**Files changed (tests and tools)**
- `tests/run_collision_tests.gd`: new test 8 (spawn-spam, attempted vs accepted vs refused) and test 9 (geometry edge cases); options `recovery=`, `passes=`, `rpasses=`, `shell=`, `only=`, `spawnlegacy`, `grab_factor=`; a first-entry counter.
- `tests/collision_metrics.gd`: exact even-odd point-in-polygon (independent of Godot's triangulation), disagreement counters, `inside_keys`.
- `tests/profile_physics.gd`: options `counts=`, `recovery=`, `passes=`, `rpasses=`, `shell=`.
- `tests/capture_collision_evidence.gd` (new): before/after screenshots.
- `README.md` (test commands), `docs/architecture/soft-body-architecture.md`, `docs/architecture/parameters-reference.md`, `docs/session-log/BASELINE-STATUS.md`.

## 5. Architectural Decisions
- **D-003-1: exhaustive nearest edge for embedded particles; windowed nearest edge for edge-skin.** Per the owner's instruction the inside case scans every edge. The edge-skin case scanned every edge first (+14% on the dragging workload), then, after measuring, only `SHELL_EDGE_WINDOW` = 3 edges around the particle that triggered the candidate, while the inside/outside decision still uses all edges. [A] The window could pick a non-nearest edge for a folded-back outline; not observed.
- **D-003-2: embedded corrections translate `pos` and `prev` together; ordinary contacts stay position-only.** Derivation: `v = pos - prev`; adding `d` to both keeps `v`; to change the velocity by `Δv` with `pos` fixed, `prev' = prev - Δv` (opposite to the velocity change). Verified by unit tests (momentum sum 0.00000, tangential and separating velocity unchanged, inward relative velocity to -0.0000).
- **D-003-3: native inside test is only a pre-filter; positives are confirmed by an even-odd count inside the existing all-edges loop** (no extra loop, §9).
- **D-003-4: schedule.** `contact_passes = 1`, `recovery_passes = 2` with an early exit when a recovery round recovers nothing (exact, because repeating on unchanged positions finds nothing), `recovery_cap_factor = 1.0` (§8).
- **D-003-5: edge-skin contact on, `shell_target_factor = 1.0`** (§10). Candidates come from the contact pass, so settled piles pay nothing.
- **D-003-6: spawn validation lives in `JellyLab`** and uses the outline plus both radii.

## 6. Verification and Testing

| Check | Command | Result |
|---|---|---|
| Collision suite, shipped defaults | `--headless --script res://tests/run_collision_tests.gd` | **PASS** [V]: `ALL COLLISION TESTS PASSED`, 95 PASS check lines, 0 FAIL (654 s when run concurrently with two other runs; re-run alone before the commit: same result, 519 s) |
| Same suite, quick matrix | `... -- quick` | **PASS** [V], 135 s |
| Same suite on the old behaviour | `... -- recovery=0 shell=0 spawnlegacy` | **FAIL** [V]: `35 COLLISION CHECK(S) FAILED` (the limiter-only state failed 27; the new spawn-spam test adds 8) |
| Existing suite | `--script res://tests/run_tests.gd` | **PASS** [V]: 43 check lines, 0 FAIL, `ALL TESTS PASSED` |
| Editor load, headless main scene | `--editor --quit`, `--quit-after 600` | **PASS** [V]: no error/warning/parse lines |
| Screenshots (windowed) | `tests/capture_collision_evidence.gd` | PASS [V]: 10 images written and inspected |
| Hand playtest, mobile, Web | n/a | **NOT RUN** |

Thresholds: nothing weakened. Two values were the owner's decisions in Step 2 (during-drag diagnostic 1.0 × particle radius, reach ≤ 84 ticks). Final-run values are in §7.

## 7. Results

### 7.1 Before / after (full suite, deterministic seeds 1-3, 12-jelly piles)
"Before" is `recovery=0 shell=0 spawnlegacy` (old collision behaviour and old spawn rule, with the Step 2 grab limiter, as shipped at the end of SESSION-002). "After" is the shipped defaults.

| Test | Before | After |
|---|---|---|
| 1 Settled pile | clean | clean (identical) |
| 2 Slow drag; 300 px jump reach | clean; 9 ticks | clean; 9 ticks (baseline before the limiter: 42) |
| 3 Fast drags (12 runs): peak depth during drag | mean 35.4 px (26.3-39.3) | **mean 0.0 px (max 0.0)** |
| 3 Embedded 10 s after release | 10 of 12 | **0 of 12** |
| 3 Mean first-entries per run | 136 | 0 |
| 4 Release and settle | **fail** (pile embedded) | pass (calm at tick 311, mean speed 0.005) |
| 5 20 repeated drags: peak inside / depth | 82 / 41.5 px | 2 / 1.5 px |
| 5 After the last release: inside | 57 (depth 35.2, overlap 2.0) | **0** (calm at tick 103) |
| 5 Peak per-substep speed (limit 21.9 px) | 21.7 px | 20.0 px |
| 6 Bounce / drop onto stack | rebound 75.6 px; 0 penetration | identical |
| 7 Every jelly grabbed (12) | 3 embedded (#0 #1 #3) | **0 embedded**; peak depths all 0.00 |
| 8 Spawn-spam (12 runs) | 8 checks fail | 0 fail |
| 9 Geometry edge cases | n/a (new; pass when calling the routine directly) | 14 of 14 pass |
| **Total failing checks** | **35** | **0** |

Attribution [V] (earlier runs of the same suite, before the edge-skin step): validated spawn alone with recovery off left 27 failures (the drag failures); recovery on with the old spawn rule left 7 failures, all spawn-spam (jellies spawned inside others).

### 7.2 Spawn acceptance and rejection (test 8)
The test requests 40 spawns per run (the lab allows at most 16 jellies, including the initial one). Intervals are ticks between requests.

| Interval | Attempted | Accepted | Refused: full | Refused: no space | Candidates rejected | Spawned overlapping | Final particles inside |
|---|---|---|---|---|---|---|---|
| 60 (3 seeds) | 40 | 15 | 25 | 0 | 0-1 | 0 | 0 |
| 20 (3 seeds) | 40 | 15 | 25 | 0 | 5-16 | 0 | 0 |
| 5 (3 seeds) | 40 | 15 | 25 | 0 | 88-141 | 0 | 0 |
| 1, seed 1 | 40 | 15 | 5 | 20 | 659 | 0 | 0 |
| 1, seed 2 | 40 | **14** | 0 | **26** | 812 | 0 | 0 |
| 1, seed 3 | 40 | 15 | 4 | 21 | 713 | 0 | 0 |

Old spawn rule, same requests [V]: 15 spawned in every run, but 1 (interval 5, seed 3) and 6-8 (interval 1, all seeds) of them overlapped an existing jelly at the instant of spawning, ending with up to 235 particles inside other jellies (depth 37.5 px, overlap 6.5 of a jelly).

### 7.3 Dragging, release and settling (final run)
- During drags: 0.0 px peak penetration across all 12 fast-drag runs (pointer 20-160 px/tick, 3 seeds), mean 0 first-entries; transient edge crossings still occur mid-drag (4-10 per sample) but no particle goes inside.
- After release (10 s): 0 inside, 0 crossings, overlap 0.0000 in all 12 + 12 runs; the pile calms (mean speed < 0.05 px/substep) at ticks 176-418; final maximum particle speed ≤ 0.06 px/substep.
- Slow drag (240 px/s) out of the pile: follows (152 of 150 px, gap 14.2 px), no penetration, clean after release.
- 20 repeated rapid drags: finite, in bounds, peak 2 particles inside at 1.5 px, clean and calm after the last release.
- Lone jelly: 300 px pointer jump reached in 9 ticks (limit 84). A single jelly has no contacts, so recovery does not touch it; the fling table in SESSION-002 §13 applies unchanged [A: not re-run].

### 7.4 Performance (`profile_physics.gd`, minimum of 3 runs, desktop, headless, µs per tick)
Same-session control = `recovery=0 shell=0`; "after" = shipped defaults.

| Jellies | Settled: control → after | Dragging bottom jelly: control → after |
|---|---|---|
| 2 | 832 → 827 | 865 → 875 |
| 6 | 2634 → 2782 (+5.6%) | 2613 → 2760 (+5.6%) |
| **10** | **4553 → 4942 (+8.5%)** | **4440 → 4847 (+9.2%)** |
| 12 | 5509 → 6058 (+10.0%) | 5453 → 5956 (+9.2%) |
| **16** | **7579 → 8360 (+10.3%)** | **7483 → 8385 (+12.0%)** |

Against the SESSION-002 recorded baseline (mean of its two runs): 10 jellies +0.2% settled, +8.6% dragging; 16 jellies +7.3% settled, +8.5% dragging. Run-to-run noise on this machine is about ±5-10% (control values varied between sessions by that much), so these figures are indicative. The overlapping-pair micro-benchmark is unchanged (12.3-12.6 µs). The 10-jelly workload is within the 15% budget [V]. **16 jellies: 8.4 ms per tick on desktop (half of a 16.7 ms frame); the cost on a phone is NOT RUN** and the per-jelly cost (about 0.5 ms) is untouched by this work. Spawn validation cost was not measured separately; it runs only on a spawn request (24 candidates × up to 16 bodies) [A: negligible].

## 8. Collision-schedule experiment
Measured the existing schedule first (one particle pass per substep; recovery, cap 0.5, one pass), then varied one thing at a time. Quick numbers are for the drag tests 3/5/7 (36 runs); these runs used the earlier point-in-polygon metric (see §9) and were before the edge-skin step. The final configuration was re-validated with the exact metric (§7).

| Schedule | Peak depth during drag mean (max) | Embedded after release (of 12) | Failing checks in tests 3/5/7 | 10-jelly cost vs control |
|---|---|---|---|---|
| Recovery off (limiter only) | 35.4 (39.3) px | 10 | 27 | n/a |
| cap 0.25, 1 pass | 26.9 (78.2) | 6 | 20 | not measured |
| cap 0.5, 1 pass | 11.8 (16.6) | 1 | 12 | about +11% |
| cap 1.0, 1 pass | 6.9 (14.4) | 1 | 7 | about +7-10% |
| cap 0.5, **2 full contact passes** | 7.4 (12.0) | 0 | 12 | not measured |
| cap 1.0, **2 full contact passes** | 2.1 (7.3) | 0 | 1 (a stuck, jittering crossing) | **+45% settled, +40% dragging** (7.1 / 6.3 ms): rejected |
| cap 1.0, 2 recovery passes, always run | 2.0 (5.6) | 0 | 0 | +23% / +21% |
| cap 1.0, 3 recovery passes | 0.3 (3.4) | 0 | 2 | not measured |
| cap 2.0, 1 recovery pass | 2.1 (7.8) | 0 | 1 | not measured |
| cap 2.0, 2 recovery passes | 0.0 (0.0) | 0 | 0 | not measured with the early exit |
| **Chosen: cap 1.0, up to 2 recovery passes, early exit** | | | 0 | **+8.5% / +9.2%** |

Reasons: repeating the full contact pass is expensive; repeating only the recovery is cheap, and the early exit makes the steady-state cost that of one pass. Cap 2.0 corrects up to about 14.7 px per call, which risks shoving the other jelly's edge particles; cap 1.0 reached the target. [A] I did not test cap 2.0 for jitter beyond the suite.

## 9. Finding: Godot's `Geometry2D.is_point_in_polygon` reports false positives
- During the final spawn-spam run an entry was reported 122 px "deep" inside a jelly of radius 54: the particle was 165 px from that jelly's centre. The jelly's polygon area was normal, but the native test triangulates the outline and, for a non-simple (momentarily self-crossing) outline, can misreport. [V: diagnostic showed `is_point_in_polygon` true for a point far outside a normal-sized outline.]
- Impact on the solver: a false positive would make recovery move an innocent particle toward the jelly. Fixed: positives are confirmed by an even-odd crossing count in the same all-edges loop. A unit test (group 9) keeps a far-away particle untouched next to a self-crossing outline.
- Impact on the tests: the metrics now use their own exact test and count disagreements. Over a full run the native test gave 16-38 false positives and 0 false negatives with recovery on, and 520 false positives in a tangled run (recovery on, old spawn rule); the old-behaviour run gave 20 false positives and 2 false negatives [V: diagnostic line printed by the suite]. The old-behaviour baseline was re-run with the exact test and is unchanged apart from one first-entry count (290 → 289), so SESSION-002's baseline stands.
- Residual risk: recovery still uses the native test as a pre-filter, so a native false negative would leave a genuinely embedded particle alone. None were seen with recovery on; two were seen in the old-behaviour run. [A]

## 10. Finding: stuck crossing state and the edge-skin contact
- With recovery and spawn validation, the quick matrix still failed one check: after 6 rapid drags the pile never calmed (mean speed 0.26 px/substep after 10 s), with 4 edge crossings and no particle inside either jelly (an edge of one jelly cutting through a corner of another). Recovery cannot see this case. [V: diagnostic script, crossings=4 → 0 after the fix.]
- Fix: the edge-skin contact (`resolve_shell_contacts`), see the architecture doc. Experiments (full suite): `shell_target_factor` 0.6 left 3 stuck crossings; 0.85 passed all geometry checks but the (borderline) speed check peaked at 22.8-22.9 px against 21.9; **1.0 passed everything** and removed all measurable penetration (mean peak depth 1.3 → 0.0 px).
- Cost: scanning all edges for every candidate was +23% on the 10-jelly dragging tick (5683 vs 4627 µs, over budget); windowing the nearest-edge search to ±3 edges brought it to +9% (§7.4) with the same suite results.
- [A] The speed check (`no particle exceeds 3 x radius per substep`) is not a stable discriminator: peaks across configurations ranged 17.1-22.9 px around its 21.9 px limit, as I noted in SESSION-002. I left it unchanged and the shipped configuration passes it (20.0 px), but it passed or failed on dynamics noise rather than on a real defect.

## 11. Remaining limitations and unverified behaviour
- **Hand playtest NOT RUN.** Drag feel, edge-skin pushes and the overall look were checked only through headless metrics and screenshots.
- **Phones/Web NOT RUN.** 16 jellies cost 8.4 ms/tick on this desktop.
- **Scenario coverage:** 12-jelly piles of identical jellies, 3 seeds, one drag pattern (up 400 px then sideways 60 px) at 5 pointer speeds, spawn-spam with 40 requests. Not covered: mixed sizes or particle counts, other material settings (soft/stiff), other drag patterns, real mouse/touch input, a variable frame rate. The dynamics are chaotic: one outcome can flip with tiny changes (the stuck case appeared only in a 6-drag run), so passing the finite matrix is evidence, not proof.
- **Edge-skin limits [A]:** a crossing between very stretched edges (longer than about 2.4× rest length) might produce no candidate; the ±3-edge window assumes the outline is not folded back near the triggering particle. Neither was observed.
- **Transient crossings** (4-10 edge crossings per sample) still occur mid-drag with no particle inside; they clear after release in every run.
- **Spawn refusal is silent:** Space/Spawn on a crowded board does nothing, as it already did at the 16-jelly cap; no user feedback was added (out of scope).
- **Not changed:** mobile cost, jelly stack softness, face orientation.
- `images/*.png.import` files appeared because the Godot editor imported the new screenshots; `images/` is untracked as a whole (it also holds the owner's `tangled-1.png`).

## 12. Process notes and corrections
- **Line endings:** my Python edit scripts wrote CRLF into several LF files. Caught by an abnormally large `git diff --stat`; all touched files were normalized to LF and the diff is now minimal [V: `git diff --stat` 8 modified files, 428+/28-, before this report and the test additions].
- **Corrections to earlier reports:** (1) SESSION-002's design (§9.2) planned detection with `Geometry2D.is_point_in_polygon` alone; that is superseded by §9. (2) SESSION-002 metrics used the native test; re-run with the exact test, same conclusions (§9).
- The Step 2 grab limiter is unchanged and still not a fix for the tangling on its own.

## 13. Evidence (screenshots, `images/`)
`step3_spawnspam_before.png` / `_after.png` (+ `_debug` variants): 16 jellies after a spawn-spam (one request per tick). Before: visibly overlapping jellies (blue under pink, purple/yellow/green merged). After: 16 separate jellies in a clean pile with contact points only along borders. `step3_drag_before_mid.png` / `_after_mid.png`: a jelly dragged out of a pile; before, another jelly sits inside the dragged one; after, none overlap. `step3_drag_*_after_release[_debug].png`: the piles 10 s after release. I inspected the before/after pairs for the spawn-spam and drag-mid shots; the 10 s after-release pair (seed 3) shows an orange jelly embedded over a blue one before and a clean pile after. Regenerate with `tests/capture_collision_evidence.gd`.

## 14. Git Checkpoint
- Branch `main`, HEAD `c9e2653`. **Nothing committed.**
- Modified: `README.md`, `docs/architecture/soft-body-architecture.md`, `docs/session-log/BASELINE-STATUS.md`, `scripts/gameplay/jelly_lab.gd`, `scripts/physics/collision_solver.gd`, `scripts/physics/grab_constraint.gd`, `scripts/physics/soft_body_world.gd`, `tests/profile_physics.gd`.
- Untracked: `docs/architecture/parameters-reference.md`, `docs/session-log/reports/SESSION-002.md`, this report, `images/` (with the new PNGs and `.import` files), `tests/capture_collision_evidence.gd`, `tests/collision_metrics.gd`, `tests/run_collision_tests.gd` (+ their `.uid` files).

## 15. Next Steps
1. **Owner review of this report and the screenshots; hand playtest** (drag out of a pile, hold Space, 16 jellies) on desktop and, if possible, a phone. Merge mechanics are not started and wait for that review.
2. Decide whether the borderline speed check should be replaced by a bound tied to the grab cap (my SESSION-002 proposal) or left as is.
3. Before Milestone 2: a mobile/Web performance budget and decisions on jelly count and particle count (16 jellies at 8.4 ms desktop is the main open risk); possible follow-ups are fewer particles per jelly, sleeping and a broad-phase grid, none started.
4. Extend the suite with mixed-size jellies and different material settings.

## 16. Session Summary
Jelly tangling was a missing mechanism, not a parameter: nothing separated a particle that had crossed into another jelly. Penetration recovery, an edge-skin contact for outlines that cross with no particle inside, and spawn validation now make the full collision suite pass (35 failures before, 0 after) at about +9% on the 10-jelly tick and +10-12% at 16 jellies, with 12/12 drag runs and 12/12 grab-every-jelly runs clean after release. Along the way the native point-in-polygon test proved unreliable for self-crossing outlines and was replaced by an exact confirmation. Hand playtest, phones and mixed-size scenarios remain unverified.
