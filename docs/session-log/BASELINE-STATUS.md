# Baseline Status

**Last updated:** 2026-11-23 (SESSION-003: penetration recovery + spawn validation; SESSION-002 records the baseline and grab limiter)
**Evidence tags:** [V] verified in SESSION-001 against the current code · [R] reported earlier · [A] assumption. Treat [V] items as [R] in later sessions until they are re-checked.

## 0. Rust physics migration (branch `feature/rust-physics-engine`)

**Updated 2026-12-01 (SESSION-014).** This section is current for the branch. Statements elsewhere in this file that predate it (implementation language, phone performance, latest commit, git status) describe `main` or earlier sessions.

| Area | State |
|---|---|
| Rust core, GDExtension, backend switch, Jelly Lab on Rust | Done; verified on Windows [V] |
| Parity with the GDScript solver | Particle state bit-identical on Windows x86-64; `rotation` differs by under 5e-16 rad [V] |
| Behaviour and collision suites | Pass on both backends, collision output identical [V] |
| Desktop physics tick, 16 jellies, release export | GDScript 7.9 ms, Rust 0.29 ms [V] |
| Android ARM64 | Libraries and test APKs build and pass static checks. **Never run on a device** |
| Web | No native library; GDScript fallback runs (headless Edge) [V] |
| iOS, macOS, Linux | Not built |
| Phone tests, hands-on playtest | **NOT RUN** (`docs/MANUAL-TEST-CHECKLIST.md`) |
| Merged to `main` | No |

Details: `docs/architecture/RUST-PHYSICS-ENGINE.md`; reports `SESSION-006` to `SESSION-014`.

## 1. Project overview
JellyPop is a casual physics-based jelly merging game (Godot 4.7.2, GDScript, GL Compatibility renderer; targets Android, iOS, Web and Windows). The code so far is a reusable 2D soft-body playground, the "Jelly Lab".

## 2. Current milestone
**Milestone 1: Jelly Lab.** Implemented and automatically verified. Manual hands-on playtest **pending**.
Next milestone: **Milestone 2: Jelly Merge Lab** (not started; scope not yet approved).

## 3. Implementation status
| Area | Status |
|---|---|
| Project setup (480×854 portrait, `canvas_items` stretch, Compatibility renderer) | Done [V] |
| Soft-body physics (Verlet, edges, bending, area, shape matching, substeps) | Done [V] |
| Floor and wall collisions with bounce and friction | Done [V] |
| Jelly-vs-jelly collisions | Particle contacts plus **penetration recovery** and **edge-skin contact** (SESSION-003) [V]; stacks slightly soft |
| Spawn validation (`JellyLab.spawn_random`) | Done [V] (SESSION-003): never spawns on top of a jelly; refuses when there is no space |
| Rendering (spline blob, gradient, gloss, face, blink) | Done [V] (screenshots) |
| Mouse drag, stretch, release, fling | Done [V] (automated input events); feel unverified |
| Keys R / Space / D / Esc / Tab | Done [V] |
| Debug overlay and tuning panel (13 parameters) | Done [V] |
| Manual playtest, phone, Web | **Not done** |

## 4. Completed features
- A jelly falls, squashes on impact (min height/width 0.47), keeps its area (≥ 0.96 of rest), rebounds and settles [V] (`tests/run_tests.gd`).
- Dragging stretches the jelly (1.26× height). It snaps back on release, and a release mid-motion flings it [V].
- Space spawns jellies at random free spots (max 16); R resets to one jelly; D toggles the debug overlay; Esc pauses [V].
- An 8-jelly pile stays finite, inside the walls and not interpenetrating (min centre distance 0.87× the radii sum) [V].
- The simulation stays stable at 15 extreme parameter settings [V].
- README, the `CLAUDE.md` workflow and this documentation system.

## 5. Partially implemented
- **Jelly-vs-jelly:** particle-vs-particle only; no push-out for deep penetration and no friction between jellies.
- **Appearance:** parameters are exposed in the Inspector (`JellyRenderer` exports) but not in the in-game panel.
- **Recovery:** the `SoftBodyWorld.body_recovered` signal exists but nothing listens to it.

## 6. Outstanding (planned, not implemented)
- Merge mechanics (tiers, merge sequence, VFX, SFX), Suika-style drop and container, and audio.
- XPBD solver (the architecture is prepared, but it is not implemented).
- Render interpolation for displays above 60 Hz.
- Mobile and Web export presets and profiling.

## 7. Architecture
See `docs/architecture/soft-body-architecture.md`. In brief:
- `SoftBodyWorld` (Node) steps all `SoftBody2D` bodies (RefCounted, packed arrays) on the 60 Hz physics tick, with 4 substeps and 6 iterations.
- Constraint classes are driven by `ConstraintSolver`, and collisions by `CollisionSolver`.
- `JellyRenderer` reads physics state only.
- `JellyLab` handles input and orchestration.

## 8. Key technical decisions (details in SESSION-001)
- D-001-1: Verlet plus PBD-style constraints with stiffness corrected for the iteration count, structured for later XPBD.
- D-001-2: The panel's **Stiffness** slider is shape-matching firmness. Perimeter springs are "Edge stretch". Based on measured feel metrics.
- D-001-3: Weak constraints (bending, shape) run once per substep, stiff ones (edges, area) every iteration. Hot loops use packed-array aliasing. Together these took 10 jellies from 13.8 ms to ~5 ms per tick.
- D-001-4: Damping acts on velocity relative to the body's mean, so falls and throws aren't slowed.
- D-001-5: The fill is drawn as a triangle fan, which never fails to triangulate.
- D-001-6: One shared `SoftBodyParams` instance for live tuning.

## 9. Known bugs and limitations
- **Jelly tangling (fixed in SESSION-003 for the tested cases) [V]:** penetration recovery plus spawn validation. Collision suite: 35 failing checks before, 0 now. The stuck "edges cross with no particle inside" state seen mid-session is handled by the new edge-skin contact. **Not covered/verified:** mixed jelly sizes, real mouse input, very stretched edges, hand playtest NOT RUN. See SESSION-003 §10.
- The feel has not been playtested by a human, on desktop or a phone [A: the defaults feel good].
- Stacks are slightly soft; a particle fully inside another jelly is not pushed out.
- Faces rotate with the body (an art decision is pending).
- Damping also damps rigid spin.
- No render interpolation.
- No ceiling: a hard upward fling leaves the screen and falls back.
- `ArenaRenderer.view_size` is hard-coded to 480×854.
- Performance on mobile and Web is unknown [A: it may need fewer substeps or particles].

## 10. Verification status (2026-11-22, Windows 11, RTX 3070)
| Check | Result |
|---|---|
| `--headless --editor --quit` (editor load) | PASS [V], no errors |
| `--headless --quit-after 300/600` (main scene) | PASS [V], no errors |
| `tests/run_tests.gd` | PASS [V], 43 check lines + summary (re-run 2026-11-23; the earlier "44" probably counted the summary line [A]) |
| `tests/capture_screens.gd` (windowed, 11 screenshots inspected) | PASS [V] |
| Physics cost, 10 jellies × 20 particles | 4.6–6.2 ms/tick across runs [V] |
| `tests/run_collision_tests.gd` (SESSION-003, default settings) | **PASS** [V]: ALL COLLISION TESTS PASSED (~10 min full; `-- quick` ~1.5 min). Same suite on the old behaviour (`-- recovery=0 spawnlegacy`): 35 checks FAIL; limiter alone (SESSION-002): 27 FAIL |
| Grab limiter: 300 px pointer-jump time | 42 ticks to 9 ticks (limit 84) [V] |
| `tests/profile_physics.gd` whole tick (min of 3 runs, recovery on) | 10 jellies 5.20 ms settled / 4.86 dragging (+5% / +9% vs the SESSION-002 baseline); 16 jellies 8.75 / 8.42 ms (+13% / ~+9%) [V, desktop only] |
| Manual mouse/touch playtest | NOT RUN |
| Android / iOS / Web | NOT RUN |

## 11. Git status and latest checkpoint
- Branch `main`, tracking `origin/main` (`git@github.com:aniketsagar/soft-body-exp.git`) [V].
- **Latest recorded checkpoint: `ce1fe6c`** "docs: record initial commit checkpoint in session log", pushed to `origin/main` on 2026-11-22 [V].
  - It builds on `49be99c` "Jelly Lab: soft-body physics playground and dev documentation", the initial commit of the whole project, also pushed [V].
  - After `ce1fe6c` there is one further **documentation-only** commit (the consistency audit, SESSION-001 §11). Its hash is in `git log`; a file cannot contain its own commit hash. No code changed after `49be99c`.
- `.godot/` is ignored. `*.uid` and `icon.svg.import` are committed with the sources.

## 12. Immediate next steps
1. Owner: review SESSION-003 (results, evidence images in `images/step3_*.png`) before any merge work. Do not start the merge mechanic until reviewed.
2. Owner: playtest the Jelly Lab (drag, spawn-spam, piles) on desktop and a phone; mobile cost of 16 jellies is the open risk. (manual plan in SESSION-001 §9). Decide face orientation and whether the defaults feel right.
3. Then plan Milestone 2 (Jelly Merge Lab) through the INSPECT → PLAN → APPROVE workflow.
