# SESSION-019: wall adhesion experiment

## 1. Session Metadata
- Session: 019
- Date: 2026-12-04
- Objective: every jelly sticks to the left and right container walls (temporary gameplay experiment).
- Starting branch / commit: `main` / `3293ee8` (= `origin/main`)
- Ending commit: not committed (owner review first)
- Machine: Windows 11, RTX 3070, Godot 4.7.2; native library from the existing `bin/windows` build (Rust unchanged)

## 2. Objective and Scope
- Intended outcome (owner brief): all jellies adhere to both vertical container walls on contact; no sliding under gravity; the jelly stays soft and deformable; other jellies collide with it normally; merging works and merge results adhere too; floor and jelly-to-jelly physics unchanged. Permanent adhesion until removal or merge.
- Approved design: particle-level pinning in gameplay code (inverse mass 0), no solver change. Jelly Grip option (a): a held jelly gets its original inverse masses back, adhesion is suspended while it is held, and it re-adheres after release where it touches a wall.
- Additional owner requirements: wall detection uses each particle's radius and anchors the centre at the wall-contact position; original inverse masses are stored and restored without accumulating errors; pins per jelly and deformation are measured; cleanup on merge, despawn and restart; only the left and right container walls, not platforms or lips.
- Out of scope: detachment, timers, energy, special jelly types, solver or Rust changes, unrelated gameplay changes, commits.

## 3. Initial State
- Walls are the edges of `SoftBodyWorld.bounds` (`JellyPopLevel.BOUNDS`, x = 14 and 466), handled per particle by `CollisionSolver.resolve_bounds_with_response` (projection, reflection with `elasticity`, tangential scaling by `1 - friction`) and `project_bounds`; Rust mirrors them in `boundary.rs` [V, code]. Friction scales tangential velocity per substep but never stops it, so jellies slid down walls.
- Every solver path in both backends treats inverse mass 0 as immovable (integrator `prev = pos`; edges, bending, area, shape, contacts, edge-skin, recovery skip or yield) [V, code: `verlet_integrator.gd`, `distance_constraint.gd`, `area_constraint.gd`, `shape_match_constraint.gd`, `collision_solver.gd`, `integrator.rs`, `constraints/*.rs`, `collision/{pair,shell,recovery}.rs`]. The Rust backend uploads `inv_masses` every tick with `set_state` (`rust_backend.gd:88`) and never writes them back.
- The grab constraint ignores inverse mass in both backends (`grab_constraint.gd` `solve`, `grab.rs`) [V, code], which is why Grip needed option (a).

## 4. Implementation Summary
- **New `scripts/gameplay/wall_adhesion.gd`** (`class_name WallAdhesion`, RefCounted):
  - `apply(world, bodies)`: for each non-static, non-suspended body and each particle with inverse mass > 0: if its centre x ≤ `bounds.position.x + r + tolerance` or ≥ `bounds.end.x - r - tolerance` (r = body particle radius), pin it: inverse mass 0, centre x set to exactly `bounds.position.x + r` or `bounds.end.x - r` (a move of at most the tolerance), `prev` set to the same point. Returns the number of new pins.
  - Per-body `Attachment` record created at the first pin: a full copy of `inv_masses` taken before any change, a per-particle pinned flag, the body's `build_revision`.
  - `suspend(body)` restores every pinned particle from the copy, drops the record and skips the body; `resume(body)` lets the next `apply()` pin it again.
  - Cleanup: `forget(body)`, `clear()`; records of bodies no longer in the world are dropped at the start of every `apply()`; a record whose `build_revision` no longer matches (body rebuilt, fresh masses) is discarded.
  - Query helpers for tests: `pinned_count`, `is_pinned`, `is_suspended`, `tracked_count`, `original_inv_mass`.
- **`jellypop_game.gd`**: `adhesion` member configured from the config; `adhesion.apply(world, _jelly_bodies())` in `_on_world_stepped()` before `_resolve_merges()` (so a merge result, which has not been stepped yet, is never pinned); `suspend` in `_begin_grip_drag`, `resume` in `_end_grip_drag`; `forget` in `_remove`; `clear` in `restart`. Header comment states the exception to "never writes particle positions".
- **`jellypop_config.gd`**: `wall_adhesion_enabled = true`, `wall_adhesion_tolerance = 0.5`.
- **`tests/run_game_tests.gd`**: 51 new checks in 8 sections (section 6.1). 169 checks in total.
- **Docs**: `JELLYPOP-MVP.md` (new "Wall adhesion" section, test list), `MANUAL-TEST-CHECKLIST.md` (G20), this report and `SESSION-019-data/`, `BASELINE-STATUS.md`.
- **Not changed**: `scripts/physics/`, `rust/`, the Jelly Lab, parity and collision tools.

## 5. Architectural Decisions
### D-019-1: adhesion is per-particle pinning done by gameplay between steps
- Reasoning: both solvers already support per-particle inverse mass 0, and the Rust backend uploads it every tick, so the feature needs no solver change and both backends give identical results.
- Alternatives: infinite static friction in the boundary response (a solver change in two implementations, plus parity work); freezing the jelly (forbidden by the brief).
- Trade-offs: contact is detected once per tick (after 4 substeps), not per substep; pins are exact and never drift, but permanent pins also lock in whatever shape the jelly had against the wall (section 7).
### D-019-2: detection tolerance 0.5 px and an exact anchor
- After a step, a particle in contact with a wall sits exactly at `bounds ± r` (projection). The tolerance only catches particles a hair away; the anchor write moves a centre by at most 0.5 px, invisible at 480 px wide.
### D-019-3: the pass runs before merges
- Every body examined has just been stepped, so it is inside the walls; a merge result appears after the pass and is examined only after its first step.
### D-019-4: Grip suspends adhesion only for the held jelly, per drag
- The owner chose option (a). Interpretation recorded here: suspension starts when a Grip drag grabs the jelly and ends when that drag ends (a Grip activation allows up to 3 drags; other jellies stay pinned throughout).

## 6. Verification and Testing
| Check | Command / method | Result | Evidence |
|---|---|---|---|
| Game tests, before writing new tests (adhesion on) | `run_game_tests.gd -- physics=rust` / `gdscript` | PASS [V], 118/118 each; outputs identical | terminal |
| Game tests, final | same | PASS [V], **169/169 on Rust and on GDScript**; output identical apart from the backend line (`diff`) | `SESSION-019-data/run_game_tests_{rust,gdscript}.txt` |
| `run_tests.gd` (lab) | headless | PASS [V], 43 | terminal |
| `run_render_invalidation_tests.gd` | headless | PASS [V], 108 | terminal |
| `run_native_backend_tests.gd` | headless | PASS [V], 57 checks; the 16 ERROR lines are its deliberate argument checks (between "expected errors start/end") | terminal |
| `run_backend_tests.gd` | headless | PASS [V], 31 | terminal |
| Collision suite quick, GDScript and Rust | `run_collision_tests.gd -- quick physics=...` | PASS [V], 40 check lines each | terminal |
| Parity quick | `pwsh tests/parity/run_parity.ps1 -Quick` | PASS [V]: rotation 1.388e-17, stiffness 1.110e-16 (one value each, as in SESSION-018); negative control detected | terminal |
| Editor load; main scene 300 frames headless | `--editor --quit`; `--quit-after 300` | PASS [V], no errors, backend rust | terminal |
| Adhesion probe, all 7 tiers on both walls, 8 s | scratch probe, both backends | identical output on both backends [V] | `SESSION-019-data/probe_rust.txt`, `probe_adhesion.gd.txt` |
| Settling over 30 s, 5 tiers on both walls | scratch probe, Rust | converges, no creep [V] | `settle_probe_rust.txt` |
| Simulated play soak, 20 min with adhesion and 20 min without, Rust | scratch script: random shots, Grip with 3 random drags when ready, restart on game over; invariants checked every tick | PASS [V], no invariant violation (details 6.2) | `soak_20min_rust.txt`, `soak_adhesion.gd.txt` |
| Same soak, 3 + 3 min, both backends | same, `minutes=3` | identical game results on both backends (only timing lines differ) [V] | `soak_3min_{rust,gdscript}.txt` |
| `cargo test`, full parity, full collision suite | n/a | NOT RUN: no solver or Rust change | |
| Windowed run, screenshots, phone | n/a | NOT RUN: no one has seen or played it | |

### 6.1 New game-test sections (all PASS on both backends)
- **Left and right walls:** a tier-1 jelly thrown at each wall adheres with 5 of 14 particles pinned; every pinned centre sits exactly at x = 19.498 (left: 14 + particle radius 5.498) or 460.502 (right), inverse mass 0; every other particle keeps its original mass; the recorded originals equal the spawn masses; no particle is pinned to the other wall.
- **No sliding (tiers 0, 3, 6, right wall):** the pinned particles do not move by a single bit for 19 s; centre moved 0.001 px or less from 10 s to 20 s; while settling it bobbed over 0.93 / 4.15 / 2.96 px; area at least 0.994 of rest and longest edge at most 1.066x rest from 10 s to 20 s; no extra pins accumulate while hanging (4 / 5 / 6).
- **Collision with an attached jelly:** a tier-3 jelly dropped on a hanging tier-2: finite; the 5 pins unmoved; free particles of the hanging jelly moved up to 11.2 px (it deforms); no particle of either inside the other (peak during impact 0); pins and masses consistent; no merge.
- **Merging at the wall:** a tier-0 jelly dropped on a hanging tier-0 merges after 7 steps into one tier-1; the sources' record is dropped; the result is pinned on its first examined step (5 pins) and holds (centre moved 0.54 px in 2 s, settling); exactly one record remains.
- **Only the container walls:** a jelly thrown against the left shelf's lip (closest gap -0.76 px, i.e. in contact) gets no pin; a jelly on the floor away from the walls has none.
- **Jelly Grip:** pressing on an attached jelly suspends it and restores the exact original masses; dragged 138 px off the wall with no pins; release resumes adhesion and it falls freely (70 px in 20 steps); dragged back against the wall (gap 0.00 px) it has no pins while held; after release it adheres again (5 pins); the recorded originals still equal the spawn masses.
- **Restart:** two attached jellies, then restart: 0 records; a new jelly has full masses and no pins.
- **No change away from the walls:** three scenarios (a jelly landing on the centre shelf; tier 0 and tier 1 colliding on the centre shelf; three straight-up shots onto the centre shelf) are bit-identical with adhesion on and off, each with a measured precondition that no jelly reached a side wall (closest gaps 176, 153 and 3 px). With the switch off nothing is pinned.

Two first drafts of these scenarios (a floor drop at x = 110 and two jellies colliding over the floor) did reach a wall (gap 0, 3 to 6 pins), so the comparison was invalid; they were replaced and the gap precondition was added.

### 6.2 Measurements
**Single jellies thrown at a wall at mid-height** (`probe_rust.txt`, identical on GDScript): 4 to 7 pins per jelly (25 to 33% of the ring), the same count at 1 s and 8 s; pinned particles moved 0.0000 px; area at least 0.987 of rest; longest edge 1.09 to 1.12x rest, against 1.08 to 1.13x for the same throws with adhesion off (landing on the floor). Tier 5 and 6 on the left reach 1.26 and 1.55x because they touch the left shelf's lip; the run without adhesion shows the same 1.55x.

**Settling** (`settle_probe_rust.txt`): a hanging jelly bobs 1 to 4 px for about 6 s; from 10 s to 30 s its centre changes by at most 0.02 px and the residual speed is about 1e-4 px per step. No creep.

**Fast hits:** jellies thrown at 700 and 1,150 px/s at the wall reached it (wall gap 0) and were pinned. A bounce that leaves the wall within one tick would not be caught; none was seen.

**Simulated play, 20 minutes each, Rust** (`soak_20min_rust.txt`):

| | Adhesion on | Adhesion off |
|---|---|---|
| Games ended (all by launcher jam) | 16, mean 72.5 s | 18, mean 64.8 s |
| Merges in ended games / Grip drags | 867 / 385 | 812 / 356 |
| Invariant violations (pin not at the wall or mass not 0; unpinned particle with mass 0; pin on a held jelly; record leaks; non-finite) | 0 | 0 |
| Share of jelly-ticks attached to a wall | 58% | – |
| Pins per attached jelly | mean 4.82, max 9 | – |
| Jellies ever more than 50% pinned | 6 (7/12, 9/14, 9/16) | 0 |
| Ticks with a jelly (not held by Grip) under 0.90 of rest area | 7,079 | 3,167 |
| Jellies under 0.90 area for 5 s or more, not held | **6** (area 0.74 to 0.88; four tier-0 with 7 or 8 of 12 pins) | 1 |
| Lowest area / longest edge, jellies not held | 0.037 / 6.16x | 0.098 / 5.33x |
| Physics step mean / max | 0.257 / 1.33 ms | 0.247 / 2.23 ms |

The extreme minima (area under 0.1, edges 5 to 6x) occur with and without adhesion. They were not traced: probably jellies just released from a Grip drag and crushed under a pile [A].

## 7. Issues and Limitations
- **Overconstraint of squashed small jellies [V, soak].** When a small jelly is pressed flat against a wall by others, more and more of its particles touch the wall and are pinned (up to 7 to 9; 58 to 67% of the ring). Because pins are permanent, it cannot round out again when the pressure goes: 6 jellies in 20 minutes stayed at 0.74 to 0.88 of their rest area for 5 s or more (1 without adhesion). Nothing became unstable or non-finite. Possible remedies, not implemented (outside the approved scope): cap pins per jelly; pin only while the jelly's area is near rest; release pins on the flattened side when the area recovers.
- **More compression overall:** ticks with a jelly under 0.90 area rose 2.2x (7,079 vs 3,167). Jellies stuck to walls cannot move out of the way, so piles press harder.
- **Hanging jellies bob for about 6 s** (1 to 4 px) before they settle. It looks like a slow wobble, not sliding.
- **Contact is checked once per tick**, not per substep: a jelly that touches a wall and leaves it within one tick does not stick. Not observed in the probes.
- **Gameplay effect:** with adhesion, games in the soak lasted longer (72.5 vs 64.8 s mean) and still all ended by launcher jam; the scripted player is random, so this says nothing about fun. 58% of jelly-ticks were attached to a wall, so the walls fill up with stuck jellies.
- **Grip on a hanging jelly is per drag:** between the drags of one Grip activation the jelly can stick again if released against a wall.
- **Corner jellies stick:** a jelly on the floor touching a side wall is pinned to the wall (as specified: every jelly, every wall contact).
- **No hands-on check:** nobody has seen it on screen or played it; feel, readability and whether squashed jellies look wrong are unknown (checklist G20).
- Corrections to earlier reports: `SESSION-018.md` §8 lists the export-script fix, the report and the status updates as uncommitted; they were committed in `73dc9a2` (HANDOVER "Known gaps"). The old report was not edited.

## 8. Git Checkpoint
- Branch `main` at `3293ee8`; **nothing committed or pushed** (owner review first).
- Modified: `scripts/gameplay/jellypop_config.gd`, `scripts/gameplay/jellypop_game.gd`, `tests/run_game_tests.gd`, `docs/architecture/JELLYPOP-MVP.md`, `docs/MANUAL-TEST-CHECKLIST.md`, `docs/session-log/BASELINE-STATUS.md`.
- New: `scripts/gameplay/wall_adhesion.gd` and `.uid`; this report; `docs/session-log/reports/SESSION-019-data/` (probe and soak scripts stored as `.gd.txt` so Godot does not load them, and their outputs).
- Owner's untracked files untouched.

## 9. Next Steps
1. Owner: review the change and play it (desktop `--path .`, or an APK with `export_apk.ps1 -Kind game -WorkingTree`), checklist G20.
2. Decide whether to keep the experiment, and whether squashed small jellies need a remedy (section 7).
3. Commit when asked.

## 10. Session Summary
Jellies now stick to the left and right container walls. A gameplay pass after each physics step pins the particles that touch a wall (inverse mass 0, centre exactly at the wall-contact position), with no change to either solver. Jelly Grip temporarily restores the original masses of the jelly it holds. 169 game checks pass with identical output on both backends, the other suites and quick parity pass, and a 20-minute simulated soak found no invariant violations. Measured caveats: small jellies pressed flat against a wall can stay flattened because their pins are permanent, and hanging jellies bob for about 6 s before settling. Nobody has played it yet.
