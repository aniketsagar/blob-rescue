# SESSION-010: Rust migration, checkpoint 4 (backends in the Jelly Lab)

## 1. Session Metadata
- Session: 010
- Date: 2026-11-30 to 2026-12-01
- Objective: put both solvers behind one interface and run the Jelly Lab on Rust.
- Starting branch / commit: `feature/rust-physics-engine` / `0598ff1`
- Ending commit: the commit containing this report (`feat(game): integrate Rust physics backend into Jelly Lab`)

## 2. Objective and Scope
- Intended outcome: selectable GDScript and Rust backends; no change to mechanics or rendering.
- Acceptance criteria: Jelly Lab works with Rust; GDScript fallback works; existing interactions work; collision suite passes.
- Out of scope: performance work, Android.

## 3. Initial State
Extension loading and tested (SESSION-009). `SoftBodyWorld.step` contained the solver.

## 4. Implementation Summary
- New `scripts/physics/backends/`: `PhysicsBackend`, `GDScriptPhysicsBackend` (the former `step` body, moved), `RustPhysicsBackend`.
- `SoftBodyWorld`: backend property, selection and fallback; `step` delegates; `_recover` renamed `recover_body`; the shell buffer moved to the GDScript backend.
- Small additions: `SoftBody2D.build_revision`, `GrabConstraint.patch_*()`, `ContactBuffer.replace()`.
- Jelly Lab: scene sets backend AUTO; the HUD shows the backend name (the only visible change).
- Tests: new `tests/run_backend_tests.gd`; the parity writer and extension tests pin the reference solver.
- Docs: "Solver backends" in the architecture document; `backend` in the parameters reference; floor height there corrected to 778.

## 5. Architectural Decisions
- **D-010-1: `SoftBody2D` remains the state;** a backend only advances it. Tests and gameplay that write bodies keep working, and a world can change backend mid-run.
- **D-010-2: the world defaults to GDScript,** the scene opts into AUTO.
- **D-010-3: full state upload every tick.** Simple and robust; its cost is measured in checkpoint 5.
- **D-010-4: the Rust backend replaces the position arrays** each tick; the note in `soft_body_2d.gd` was updated.
- **D-010-5: non-finite recovery stays in the world,** so warnings, signals and grab release are identical.

## 6. Verification and Testing
Desktop, Windows. "Working tree" includes the uncommitted SESSION-005 renderer; "staged tree" is an export of the index without it.

| Check | Command / method | Result |
|---|---|---|
| Collision suite, full, Rust | `-- physics=rust` | PASS [V], 95/95, 154 s; verdict and metric lines (167) identical to the pre-change baseline |
| Collision suite, full, GDScript after the move | `-- physics=gdscript` | PASS [V], 95/95, 505 s; identical to the baseline |
| Behaviour tests, default / gdscript / rust | `run_tests.gd` | PASS [V] 43/43 each; 10 jellies 0.18 ms (Rust) and 5.79 ms (GDScript) per tick, one run each |
| Redraw invalidation, Rust and GDScript | `run_render_invalidation_tests.gd` (uncommitted test) | PASS [V] 108/108 each |
| Backend tests, both trees | `run_backend_tests.gd` | PASS [V] 31/31: selection, 1,219-tick lockstep of two labs and of a lab switching every 7 ticks (positions, bounds, contacts, grab identical; rotation within 2.2e-16), NaN recovery, 16-jelly limit, debug view, engine physics tick, 60 scene entries with no leaked world or object |
| Extension tests, both trees | `run_native_backend_tests.gd` | PASS [V] 57/57 |
| Staged tree: behaviour tests and quick parity | export, `--import`, tests, `run_parity.ps1 -Quick` | PASS [V] |
| Missing library (fresh clone) | scratch copy | PASS [V]: load error logged, warning, GDScript runs, behaviour tests pass |
| Rollback: argument, project setting, scene property, deleting `bin/` | scratch copies | PASS [V] each selects GDScript |
| GDScript step cost after the move | `profile_physics.gd`, one run | [M] 16 jellies 9.14 / 8.86 ms against 9.10 / 8.75 before; 12 dragging 7.39 against 6.82 |
| Windowed rendering, real mouse input, hands-on play | | NOT RUN |

## 7. Issues and Limitations
- **Found and fixed: a test that passed while skipping checks.** The first version of `run_backend_tests.gd` read `JellyRenderer.draw_count`, which exists only in the uncommitted SESSION-005 renderer. On the staged tree a script error skipped four checks and the run still reported success. The test now uses the engine's `draw` signal, and both new test files fail when a section does not finish (verified with an injected error).
- A grab on a body outside the world is ignored by the Rust backend; the game never does this.
- A fresh clone without built libraries logs one engine error at start.
- Interaction was exercised through synthetic input events and direct calls, not by a person.

## 8. Git Checkpoint
Files listed in section 4. The architecture document is committed with this checkpoint's section only; its uncommitted SESSION-005 text stays in the working tree.

## 9. Next Steps
Checkpoint 5: desktop benchmarks.

## 10. Session Summary
The Jelly Lab now runs on the Rust solver and can switch to GDScript by argument, setting or property. Both backends produce collision-suite output identical to the original code and stay bit-identical in lockstep on positions and contacts.
