# SESSION-001: Jelly Lab implementation and documentation system (initial retrospective baseline)

> **Nature of this report.** The documentation system did not exist while the Jelly Lab was built. Both happened in the same Claude Code session on 2026-11-22: first the implementation, then this documentation. Sections 3–5 are a **retrospective** record written at the end of the session from the session's own work. Every [V] item in §6 was re-run or re-inspected against the final code during the documentation phase, unless marked otherwise.

## 1. Session Metadata
- **Session:** 001
- **Date:** 2026-11-22
- **Objective:** (a) Initialize the Godot project and implement Milestone 1, the Jelly Lab soft-body playground. (b) Establish persistent development documentation and session logging.
- **Starting branch / commit:** `main` / none (the repository had no commits)
- **Ending commits** (both pushed to `origin/main` on the owner's instruction):
  - `49be99c`: initial commit of the whole project
  - `ce1fe6c`: follow-up documentation commit recording that checkpoint
  - Later documentation-only corrections are listed in §11.

## 2. Objective and Scope
**Intended outcome:** a reusable 2D soft-body playground and a documentation baseline for future sessions.

**Acceptance criteria (from the owner's brief):**
- A colourful jelly falls, hits the floor, visibly deforms, bounces, wobbles and settles.
- It can be grabbed and stretched with the mouse; additional jellies can be spawned.
- The debug visualization toggles; the project opens in Godot 4.7.2 without script or resource errors.
- The code is understandable and reusable for the Jelly Merge Lab.
- Documentation: `CLAUDE.md`, the session-log README, the baseline, this report, and the methodology doc, all reflecting the actual code.

**Explicitly out of scope:** merge mechanics, drop/container gameplay, audio, XPBD, export presets, GDExtension/C++, and committing.
*(Superseded for committing: later in the session the owner instructed "commit everything and push". See §8.)*

## 3. Initial State
- The repository was initialized, with branch `main` and no commits. It contained only `.claude/skills/engineering-workflow/` (`SKILL.md`, `README.md`): the owner's evidence-first workflow skill.
- No Godot project, README or CLAUDE.md existed.
- **Environment finding:** the Godot path in the brief, `E:\Godot_v4.7.2-stable_win64.exe`, is a directory. It contains `Godot_v4.7.2-stable_win64.exe` and `Godot_v4.7.2-stable_win64_console.exe`. `--version` returned `4.7.2.stable.official.ed1daf0bf`.

## 4. Implementation Summary
**Created: project files**
- `project.godot`: 480×854, `canvas_items` stretch, portrait, GL Compatibility on desktop and mobile, dark clear colour, main scene `res://scenes/main/jelly_lab.tscn`.
  - Note: by the time of the documentation phase it had been re-saved by the Godot editor, which dropped the explicitly written default-valued keys (`stretch/aspect="keep"`, `physics_ticks_per_second=60`, `emulate_mouse_from_touch=true`). The effective behaviour is unchanged, and all checks were re-run afterwards [V].
- `icon.svg` and `.gitignore` (`.godot/`, `/android/`, `/build/`).

**Created: scenes**
- `scenes/main/jelly_lab.tscn`
- `scenes/jelly/jelly.tscn`

**Created: physics (`scripts/physics/`)**
- `soft_body_params.gd`: `SoftBodyParams`, the material resource.
- `soft_body_2d.gd`: `SoftBody2D`; `build`, `compute_signed_area`, `compute_centroid`, `compute_rotation`, `update_derived`, `is_state_finite`.
- `verlet_integrator.gd`: `VerletIntegrator.integrate`.
- `distance_constraint.gd`: `DistanceConstraint`, a batched SoA solver.
- `area_constraint.gd`: `AreaConstraint`.
- `shape_match_constraint.gd`: `ShapeMatchConstraint`.
- `constraint_solver.gd`: `ConstraintSolver.iteration_stiffness`, `solve_iteration`, `solve_substep`.
- `collision_solver.gd`: `CollisionSolver.resolve_bounds_with_response`, `project_bounds`, `solve_body_pair`, and the inner class `ContactBuffer`.
- `grab_constraint.gd`: `GrabConstraint.begin`, `release`, `solve`.
- `soft_body_world.gd`: `SoftBodyWorld.step`, `pick_body`, `_recover`.

**Created: gameplay, rendering and UI**
- `scripts/gameplay/jelly_controller.gd`: `setup`, `rebuild`, `despawn`.
- `scripts/gameplay/jelly_lab.gd`: `reset_lab`, `spawn_jelly`, `spawn_random`, `rebuild_all`, `refresh_masses`, `toggle_debug`, `toggle_pause`, `_unhandled_input`.
- `scripts/rendering/jelly_renderer.gd`: hull, then Catmull-Rom outline, fan fill, highlights, face.
- `scripts/rendering/physics_debug_draw.gd`
- `scripts/rendering/arena_renderer.gd`
- `scripts/ui/debug_panel.gd`: table-driven sliders and buttons; collapsible.

**Created: tests and tools (`tests/`)**
- `run_tests.gd`: 44 behavioural checks.
- `capture_screens.gd`: windowed screenshots driven by input events.
- `tune_sweep.gd`: feel metrics against parameters.
- `profile_physics.gd`: per-component microbenchmarks.

**Created: documentation**
- `README.md`
- `CLAUDE.md`
- `docs/session-log/README.md`
- `docs/session-log/BASELINE-STATUS.md`
- `docs/session-log/reports/SESSION-001.md`
- `docs/architecture/soft-body-architecture.md`
- `docs/AI-ASSISTED-DEVELOPMENT-AND-VERIFICATION.md`

**Generated by Godot:** `*.gd.uid` for each script, and `icon.svg.import`.

**Technical details:** see `docs/architecture/soft-body-architecture.md`. The defaults at the end of the session are:

| Parameter | Value |
|---|---|
| Gravity | 1400 px/s² |
| Substeps / iterations | 4 / 6 |
| Particles | 20 |
| Radius | 54 px |
| Mass | 1 |
| Stiffness (shape matching) | 0.015 |
| Edge stiffness | 0.35 |
| Bending | 0.12 |
| Area | 0.5 |
| Pressure | 1.0 |
| Damping | 1.2/s |
| Elasticity | 0.35 |
| Friction | 0.06 |
| Play area | walls at x = 14 and 466, floor at y = 778, open top |
| Max jellies | 16 |

## 5. Architectural Decisions

### D-001-1: Verlet + PBD-style constraints, structured for XPBD
- **Reasoning:** the brief required Verlet with a later XPBD migration. PBD projection on Verlet positions is simple and stable.
- **Alternatives:** mass-spring forces (stiff springs need tiny timesteps and are unstable at high stiffness); XPBD immediately (the brief said start with Verlet).
- **Trade-offs:** PBD stiffness depends on the substep size; this is mitigated by `iteration_stiffness()`.
- **Future:** the XPBD change is local to the constraint classes and `ConstraintSolver`.

### D-001-2: The "Stiffness" slider maps to shape-matching firmness, not perimeter springs
- **Reasoning:** `tests/tune_sweep.gd` showed that edge stiffness between 0.12 and 0.55 barely changed squash (0.54) or stretch (1.17–1.18). Shape stiffness from 0 to 0.2 changed squash from 0.37 to 0.80 and stretch from 1.53 to 1.06, monotonically. A slider labelled "resistance to deformation" must actually change deformation.
- **Alternatives:** keep edges as "Stiffness" (misleading); scale every constraint from one slider (couples unrelated effects).
- **Trade-offs:** the term "stiffness" now means firmness. This is documented in `soft_body_params.gd` and the README. Perimeter springs are exposed as "Edge stretch".
- **Future:** per-tier materials can vary firmness independently.

### D-001-3: Performance structure: weak constraints per substep, aliased packed arrays
- **Reasoning:** the first implementation measured **13.8 ms/tick for 10 jellies**, too slow for the mobile targets. `tests/profile_physics.gd` showed roughly 41 µs per body per iteration. A probe found that local aliases of packed arrays are about 2× faster than repeated `body.positions[i]` property access (4.1 µs vs 7.9 µs). The same probe showed that in Godot 4.7.2 **such aliases share storage**: writing to the local changed the member. Bending and shape matching are weak, so they don't need iterative convergence.
- **Result:** about 4.6–6.2 ms/tick for 10 jellies, measured across runs.
- **Alternatives:** fewer substeps (less stable contacts); GDExtension (excluded by the brief).
- **Trade-offs:** the code relies on a GDScript semantic. It is documented in `SoftBody2D`, and a change would show up as test failures.
- **Future:** if mobile is still slow, reduce substeps or particles, then consider native code.

### D-001-4: Damping relative to the body's mean velocity
- **Reasoning:** "damping = reduction in oscillation". Global velocity damping would also slow falls and throws.
- **Trade-off:** it also damps rigid spin.
- **Future:** subtracting the rigid rotation, as in Müller-style damping, would preserve spin.

### D-001-5: Visual edge equals collision edge, and the fill is a triangle fan
- **Reasoning:**
  - Inflating the hull by the particle radius makes visible contact match physical contact.
  - `draw_polygon` triangulation can fail on self-intersecting outlines during extreme drags. A centroid fan always draws.
- **Trade-off:** overlapping folds would draw with double alpha. This is rare because shape matching prevents folding.

### D-001-6: One shared `SoftBodyParams` resource
- **Reasoning:** live tuning of all jellies from a single panel.
- **Future:** the merge game needs one instance per tier.

### Rejected or abandoned
- `SoftBodyParams.stiffness` as perimeter stiffness, superseded by D-001-2.
- An early code comment claimed packed arrays are copy-on-write, so writes through locals would copy. The probe disproved this, and the comment was corrected (D-001-3).

## 6. Verification and Testing
All runs used `G=/e/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe` on Windows 11 with an RTX 3070. The "Final" column is the documentation-phase re-run against the final code, after the editor re-saved `project.godot`.

| Check | Command / method | Final result | Evidence |
|---|---|---|---|
| Godot version | `"$G" --version` | PASS [V] | `4.7.2.stable.official.ed1daf0bf` |
| Import and class registration | `"$G" --headless --path . --import` | PASS [V] | 16 global classes registered, exit 0 |
| Editor load | `"$G" --headless --path . --editor --quit` | PASS [V] | exit 0, no error or warning lines |
| Main scene runtime | `"$G" --headless --path . --quit-after 300` | PASS [V] | exit 0, no errors |
| Behavioural suite | `"$G" --headless --path . --script res://tests/run_tests.gd` | PASS [V], 44/44 | `ALL TESTS PASSED`, exit 0 |
| Windowed visual run | `"$G" --path . --script res://tests/capture_screens.gd -- <scratch>/captures2` | PASS [V] | 11 PNGs; inspected spawn, settled, drag-stretch, multi-jelly, debug overlay and panel |
| Feel metrics | `tests/tune_sweep.gd` | Informational [V] | Table in D-001-2 |
| Manual mouse/touch play by a human | none | **NOT RUN** | |
| Android / iOS / Web | none | **NOT RUN** | |

**`run_tests.gd` coverage (automated, deterministic stepping at 1/60 s):**

- **Fall and settle:**
  - Falls 44 px in 0.25 s.
  - Reaches the floor at tick 36.
  - Impact squash: min height/width 0.47.
  - Area ratio stays ≥ 0.96.
  - Rebounds upward.
  - Settles: mean speed under 0.05 px/step after 12 s.
  - Rest area ratio 0.998, rest h/w 0.91, not through the floor.
- **Drag and fling** (real `InputEventMouseButton`/`Motion` through the viewport):
  - A press starts the grab.
  - Peak height goes from 100 to 126 px while pulled.
  - Release ends the grab, and the jelly snaps back (h/w 0.91).
  - Fling: vy ≈ −1046 px/s at release; the jelly then rises 341 px.
- **Keys** (`InputEventKey`): Space ×2 makes 3 bodies; R resets to 1 at the start position; D toggles on and off; Esc pauses and resumes.
- **Pile of 8:** finite state, inside the bounds, min centre distance 0.87× the radii sum after 15 s.
- **Stable at extremes:** stiffness 0 and 0.5; edge stiffness 0.02 and 1.0; iterations 1 and 20; substeps 1; gravity 4000; damping 0 and 8; elasticity 1; mass 0.2 and 10; particles 8 and 40; all soft.
- **Performance:** under 8 ms/tick for 10 jellies. Measured 4.64 ms in the final run, 4.79–6.20 ms in earlier runs this session.

**Runtime observations [V]:**
- The HUD showed 143–144 FPS with 1–7 jellies, and 0.6–3.4 ms of physics per tick.
- The first frames ran at about 5 FPS during startup, so a wall-clock-timed "impact" screenshot caught the jelly still falling. Impact squash is therefore evidenced by the headless test, not by that screenshot.

**Partially verified:**
- **Touch input:** it relies on Godot's default mouse emulation [A]. No real touch device was used.
- **Panel sliders:** the panel was visually inspected, and parameter effects were tested by setting properties directly. Slider dragging was not exercised by a test.

## 7. Issues and Limitations
**Bugs found and fixed this session:**
1. Physics too slow (13.8 ms/tick for 10 jellies); fixed via D-001-3.
2. A misleading code comment about packed-array semantics; corrected.
3. The "Stiffness" parameter had negligible effect; remapped via D-001-2.
4. **Test bug:** mouse events were injected with `push_input(event)`, which applied the window stretch transform, so the grab never started. Fixed with `push_input(event, true)` (local coordinates).
5. **Test bug:** the fling scenario threw the jelly into the right wall. Changed to an upward fling.
6. **Test weakness:** stretch was measured after the hold, when the jelly had lifted off. Now the peak during the drag is measured.

**Outstanding limitations and technical debt:**
- Jelly-vs-jelly is particle-vs-particle only and runs once per substep, so stacks are soft. There is no deep-penetration push-out and no inter-jelly friction.
- Faces rotate with the body; damping also damps spin; no render interpolation; no ceiling.
- `ArenaRenderer.view_size` is hard-coded; the HUD string and debug `str(i)` allocate per frame (UI and debug only).
- Unused API:
  - `SoftBodyWorld.body_recovered` (no listener)
  - `SoftBody2D.translate()` and `set_step_velocity()` (no callers)
  - `ShapeMatchConstraint.setup()` (a no-op kept for symmetry)
- (Resolved within the session: the `tests/*.gd.uid` files were generated by the editor-load check and are committed. This line was changed in `ce1fe6c`; the original wording is in §11.)

**Unverified assumptions:**
- [A] The defaults feel good to a human.
- [A] Performance is acceptable on mid-range phones and Web.
- [A] Touch drag behaves like mouse drag.

**Corrections to earlier reports:** none (first report).

## 8. Git Checkpoint
- Branch `main`, remote `origin` = `git@github.com:aniketsagar/soft-body-exp.git`.
- *Historical:* at the end of the documentation phase, before any commit, every file was untracked (`git status --short`) [V].
- On the owner's instruction ("commit everything and push"), I made these commits:
  1. **`49be99c`** "Jelly Lab: soft-body physics playground and dev documentation"
     - Contents: 55 files, 3309 insertions: the project, scenes, scripts, tests, `.uid`/`.import` files, docs, `CLAUDE.md` and `.claude/skills/engineering-workflow/`.
     - Push: `git push -u origin main` created `main` on the remote (`* [new branch] main -> main`), and local `main` now tracks `origin/main` [V].
  2. **`ce1fe6c`** "docs: record initial commit checkpoint in session log"
     - Contents: documentation only. It changed `BASELINE-STATUS.md` and this report's §1, §7, §8 and §9 (see §11 for the original wording).
     - Push: `49be99c..ce1fe6c main -> main` [V].
     - After this push, `git status -sb` showed `## main...origin/main` with no changes: a clean working tree, in sync with the remote [V].
- The documentation consistency audit made a further documentation-only commit after `ce1fe6c`; see §11. A file cannot record its own commit hash, so that hash is found with `git log`.

## 9. Next Steps
**Immediate:** the owner playtests the Jelly Lab manually.
1. Press F5. The jelly should drop, squash, bounce, wobble, and rest in about 3–4 s.
2. Pull the top of the jelly upward. It should stretch, then snap back when released.
3. Flick upward fast. It should fly up and come back down.
4. Press Space 5 times. The jellies should pile up without sinking into each other.
5. Press D for the overlay, and Tab for the panel. Sweep Stiffness from 0 to 0.2 and press R each time.

Failure signs: resting jitter, passing through the floor or another jelly, an outline folding inside out, stutter.

**Remaining for Milestone 1:** the manual playtest and the decisions it informs (face orientation, default tuning).

**Blockers:** none technical; owner input is needed for the feel decisions.

**Recommended next increment:** Milestone 2 planning (Jelly Merge Lab):
- jelly tiers
- equal-tier contact detection
- the merge sequence: compress → absorb → expand → wobble

Plan and approve it before implementation.

## 10. Session Summary
The project went from an empty repository to a working Godot 4.7.2 Jelly Lab: particle-and-constraint soft bodies with area preservation, bending, shape-matching firmness, wall and jelly collisions, drag and fling, a glossy procedural renderer, a debug overlay and a tuning panel. The physics was optimized from 13.8 to about 5 ms per tick for 10 jellies. A 44-check automated suite passes. A persistent documentation and session-logging system (`CLAUDE.md`, `docs/`) now records this baseline. Everything is committed (`49be99c`, followed by the documentation commit `ce1fe6c`) and pushed to `origin/main`. Hands-on playtesting is the main gap in verification.

## 11. Revision History and Corrections
This report was revised within SESSION-001 after it was first written. The original text is preserved in commit `49be99c` (`git show 49be99c:docs/session-log/reports/SESSION-001.md`).

**Revised in `ce1fe6c`** (recording the commit and push). These edits replaced text in place without a marker; this note makes them explicit.
- §1, original: "**Ending commit:** not committed (no instruction to commit)". Replaced with the commit hashes.
- §7, original: "`tests/*.gd` have no `.uid` files yet; Godot will generate them on the next editor scan." This was true when written. Godot later generated the files and they were committed.
- §8, original: "Branch `main`; no commits exist. … Uncommitted changes: all of it. A commit is awaiting the owner's instruction." This was true when written, before the owner instructed the commit.
- §9, original: "…(face orientation, default tuning), plus an initial commit if the owner approves." Superseded by the commit.

**Revised in the documentation consistency audit** (a documentation-only commit after `ce1fe6c`; hash in `git log`):
- §1 now lists both `49be99c` and `ce1fe6c`.
- §2 marks the "committing is out of scope" statement as superseded.
- §7 points to this section for the original `.uid` wording.
- §8 is corrected. It previously said `ce1fe6c` changed "only this section, §1 and `BASELINE-STATUS.md`", but it also changed §7 and §9. §8 now records `ce1fe6c` and its push, and labels the untracked-files statement as historical.
- §10 now mentions the commits.
- This §11 was added.
- In `BASELINE-STATUS.md`, `ce1fe6c` is now identified as the latest recorded checkpoint.
