# SESSION-017: JellyPop MVP game loop

## 1. Session Metadata
- Session: 017
- Date: 2026-12-03
- Objective: implement the first playable JellyPop MVP (aim → shoot → collide → merge → combo → Jelly Grip → rearrange → chain merge) on the existing Rust soft-body physics, in one autonomous pass.
- Starting branch / commit: `main` / `ec3da22` (= `origin/main`)
- Ending commit: not committed

## 2. Objective and Scope
- Intended outcome: the owner's brief: bottom launcher with aiming guide; at least 6 tiers with a central definition; same-tier merges into real larger soft bodies with feedback; chain merges; platforms (horizontal and vertical) in the existing collision system; combo; the Jelly Grip superpower using the existing drag mechanism; score, best score (persisted), combo, next preview, grip meter, pause, resume, restart, game over; danger zone; portrait mobile UI; tests; documentation.
- Explicit owner instructions for this session: work autonomously without approval gates for individual decisions; no physics replacement or port, no new physics algorithm, no unrelated optimization; no commits; no destructive git commands.
- Out of scope (per brief): leaderboards, monetization, shop, modes, progression, moving platforms, inventory, level editor.

## 3. Initial State
- Jelly Lab only; no tiers, merging, levels, scoring, saving or audio [V, code inspection].
- Physics facts the design relies on [V, code]: per-body `SoftBodyParams` reach both backends (`rust_backend.gd` uploads them per body); every solver path (integration, edges, bending, area, shape matching, particle contacts, edge-skin, recovery) skips or fully yields for inverse mass 0, in GDScript and Rust (`integrator.rs`, `constraints/*.rs`); the Rust adapter accepts any ring outline through `set_structure`/`set_state`; the `GrabConstraint` is displacement-limited.
- Untracked owner files (`session-info.md`, `export_presets.cfg`, `rust-migration.md`, `images/*`) were present and left untouched.

## 4. Implementation Summary
- **Physics layer (no solver change):**
  - `SoftBody2D.build_static_outline(outline, particle_radius)` and `is_static`: an immovable particle ring along a polygon (all inverse masses 0); `update_mass()` keeps statics at 0; `build()` resets the flag.
  - `SoftBodyWorld.stepped(dt)` signal at the end of `step()`.
- **Gameplay** (`scripts/gameplay/`): `jellypop_game.gd` (game controller), `jelly_tiers.gd` (7 tiers), `jellypop_config.gd` (all tunables), `jellypop_level.gd` (bounds, 7 platforms incl. 2 vertical lips, launcher base wedge), `merge_rules.gd`, `combo_tracker.gd`, `jelly_grip.gd`, `save_data.gd`; `jelly_controller.gd` gains `tier`, `jelly_id`, `age`, `merging`.
- **Rendering / audio / UI:** `level_renderer.gd`, `launcher_renderer.gd`, `game_effects.gd`, `jelly_icon.gd`, `audio/game_sfx.gd` (synthesised sounds), `ui/game_hud.gd`.
- **Scene:** `scenes/main/jellypop_game.tscn`, now the project's main scene (`project.godot`). The lab scene is unchanged.
- **Tests:** `tests/run_game_tests.gd` (104 checks).
- **Docs:** new `docs/architecture/JELLYPOP-MVP.md`; README, CLAUDE.md, `soft-body-architecture.md`, `MANUAL-TEST-CHECKLIST.md` updated.
- Design details (merge rules, timing, grip leash, danger and jam, screen fitting) are in `JELLYPOP-MVP.md`.

### Changes made during validation (each driven by a measurement)
| Finding | Evidence | Change |
|---|---|---|
| Angled shots could not reach the upper shelves | scratch probe: 25° shot peaks ~350 px up | launch 1080 → 1150 px/s (below the 1,195 px/s limit of tier 0), gravity 1100 → 1050 |
| Combos far too easy (combo x11 in 24 shots) | windowed scripted session, screenshot 04 | combo window 2.5 → 2.0 s; grip combo bonus 8 → 6 per level, capped at 4 levels |
| Game over screen still showed an active Grip; "New best!" missed after a pause | screenshots 08 and code reading | `JellyGrip.cancel()` on game over; new best compared with the best at the start of the run |
| Game never ended: 223 of 290 shot attempts were bumps because jellies rested on the launcher | 6-minute simulated soak | launcher-jam game over (4 s blocked) and timers that drain at 2x instead of resetting |
| A merge result overlapped a neighbour for 109 ticks (1.8 s) | 20-minute soak, event log (merge result age 0) | `merge_position()`: least-overlap candidate placement; afterwards no overlap streak over 2 ticks in 30 minutes |
| Audio playbacks reported as leaked at exit in headless tests | `--verbose` leak list | players stopped on exit; no playback in headless runs (dummy driver never releases them) |

## 5. Architectural Decisions
### D-017-1: Platforms are static soft bodies, not a new collider type
- Reasoning: the brief requires platforms in the existing collision system; zero inverse mass is already handled by every solver path in both backends, so no solver code changes and parity is unaffected.
- Alternative: a box/segment collider in `CollisionSolver` and the Rust core (a solver change in two implementations plus parity work).
- Trade-off: platforms are part of the O(B²) pair loops (8 static bodies); the Rust step stays under 1.3 ms in all soaks. Platform rings must be thick enough (12 px between particle centres) that recovery never pushes a particle out of the far side.
### D-017-2: Game logic runs after each physics step (`SoftBodyWorld.stepped`)
- Body creation and removal happen only between steps; all timers use simulated time, so tests are deterministic and both backends give identical game results.
### D-017-3: Jelly Grip uses the existing `GrabConstraint` with a leash
- The target is kept within 1.6 radii of the jelly's centre so the jelly is pulled through the world (colliding) instead of being stretched toward a pointer behind a platform. No physics change.
### D-017-4: Launcher jam ends the game
- With gravity and a bottom launcher, the floor beside the launcher fills first. Covered launch spot → shot bumps the covering jelly; covered for 4 s (accumulated, draining at 2x) → game over. Gives the shelves a purpose (store jellies away from the launcher).
### D-017-5: Merges replace bodies instantly
- Two bodies removed, one larger body created (a real soft body with the next tier's params), placed with least overlap. No animated absorption yet.

## 6. Verification and Testing
Windows 11, RTX 3070, Godot 4.7.2, native library built before this session (Rust code unchanged).

| Check | Command / method | Result | Evidence |
|---|---|---|---|
| Import, editor load | `--headless --import`; `--headless --editor --quit` | PASS [V], no errors | terminal |
| Main scene (now the game) headless 300 frames | `--headless --path . --quit-after 300` | PASS [V], backend rust, no errors | terminal |
| Game tests, Rust | `--script res://tests/run_game_tests.gd -- physics=rust` | PASS [V], 104/104 | terminal |
| Game tests, GDScript | same, `-- physics=gdscript` | PASS [V], 104/104; output identical to Rust apart from the backend line | `diff` of the two outputs |
| `run_tests.gd` (lab) | headless | PASS [V], 43/43 | terminal |
| `run_render_invalidation_tests.gd` | headless | PASS [V], 108/108 | terminal |
| `run_native_backend_tests.gd` | headless | PASS [V], 57 checks | terminal |
| `run_backend_tests.gd` | headless | PASS [V], 31 checks | terminal |
| Collision suite, GDScript quick | `-- quick physics=gdscript` | PASS [V], 40 check lines | terminal |
| Collision suite, Rust full | `-- physics=rust` | PASS [V], 95 check lines | terminal |
| Parity quick | `pwsh tests/parity/run_parity.ps1 -Quick` | PASS [V]: 52 scenarios, 26,458 ticks, 0 structural mismatches, largest difference 4.4e-16 (as in SESSION-016); negative control detected | terminal |
| `cargo test`, clippy | n/a | NOT RUN (no Rust change) | |
| Windowed scripted session with screenshots (start, aiming guide, merges, grip, pause, game over, 432×960 and 800×640 windows) | scratch script, real input events, `--fixed-fps 60` | PASS [V]: screens render as designed; 139–144 FPS uncapped, physics 0.36 ms with 11 jellies | screenshots inspected (scratchpad, not kept) |
| Simulated play soak, Rust, 30 min | scratch script: random aims, grip when ready, restart on game over | PASS [V]: 23 games (43–160 s), 574 merges, tier 6 reached, 64 grips; no non-finite state; jelly-in-jelly streak ≤ 2 ticks; particles inside platforms: 2 particle-ticks total (transient, recovered next tick); step mean 0.225 ms, max 1.11 ms | terminal |
| Simulated play soak, GDScript, 4 min | same | PASS [V]: same first two games as Rust; no non-finite state; no platform penetration; step mean 7.5 ms, max 14.8 ms | terminal |
| Android APK export (game is the main scene) | `pwsh tests/android/export_apk.ps1 -Kind game -WorkingTree -OutDir <scratch>` | PASS [V]: debug and release APKs, export errors 0, native library included, 16 KB alignment and signature checks PASS; exported `project.godot` main scene = `jellypop_game.tscn`. APKs not installed anywhere | terminal |
| Android device run | n/a | NOT RUN: no device attached (`adb devices` empty) | terminal |
| Hands-on playtest (desktop or phone) | n/a | **NOT RUN**. Scripted input and screenshots are not a playtest | |

### 6.1 Game test coverage
Tiers (≥ 6, growth, colours, launch below the integrator limit); level statics (inverse mass 0, vertical platform, merge result cleared of platforms); shooting (tier, next queue, velocity, reload, aim clamp); input aim and release, HUD tap does not shoot; bump when blocked; straight-up shot cannot pass the centre shelf and never enters a platform; same-tier merge (one merge, sources removed, real tier-1 body, score); different tiers touching for 108 of 120 steps do not merge; cooldown, one merge per jelly, spawn order, no orphan bodies; chain merge 0+0→1, 1+1→2 with combo 2, exact score and grip charge; combo reset; combo tracker; grip state machine (charge, ready, activate, no charge while active, 3 drags, duration, cancel); grip dragging (follows the pointer, largest particle move 35.7 px per tick against a 48.6 px limit, finite, no platform penetration, cannot be pulled through a shelf, ends after 3 drags); pause; brief danger visit; game over (and no shooting, grip, aiming or merging after it); launcher jam; restart cleanup (bodies, grab, score, combo, grip, timers, launcher, queue, nodes freed); best score persistence (also after a pause); platforms bit-identical after all tests.

### 6.2 Not verified
- Feel, difficulty and readability for a person; touch input on a real screen; Android back, pause on app switch and screen lock (code paths exist, not exercised); audio audibility (headless runs are silent by design; windowed runs played sounds but nobody listened).
- Web export; iOS.

## 7. Issues and Limitations
- Physics is unchanged, so earlier limitations remain: no friction between jellies; mixed jelly sizes are not covered by the collision suite (the game tests and soaks exercise them, but they are not a collision suite).
- Merges are instant replacements (no absorb animation). Sounds are simple tones. One fixed level. Shots only use the three smallest tiers. Difficulty untuned for people (scripted random play lasts 1–2 minutes).
- Merge placement overlap is reduced, not eliminated: leftover overlap is resolved by penetration recovery over a few ticks.
- The 2 particle-ticks inside a platform in the 30-minute soak were not traced to a cause (transient).
- The aiming guide ignores other jellies and wall bounces.
- Corrections to earlier reports: none.

## 8. Git Checkpoint
- Branch `main` at `ec3da22`; nothing committed.
- Modified: `CLAUDE.md`, `README.md`, `project.godot`, `docs/MANUAL-TEST-CHECKLIST.md`, `docs/architecture/soft-body-architecture.md`, `docs/session-log/BASELINE-STATUS.md`, `docs/session-log/HANDOVER.md`, `scripts/gameplay/jelly_controller.gd`, `scripts/physics/soft_body_2d.gd`, `scripts/physics/soft_body_world.gd`.
- New: `scenes/main/jellypop_game.tscn`; `scripts/gameplay/{jellypop_game,jelly_tiers,jellypop_config,jellypop_level,merge_rules,combo_tracker,jelly_grip,save_data}.gd`; `scripts/rendering/{level_renderer,launcher_renderer,game_effects,jelly_icon}.gd`; `scripts/audio/game_sfx.gd`; `scripts/ui/game_hud.gd` (all with `.uid`); `tests/run_game_tests.gd` (and `.uid`); `docs/architecture/JELLYPOP-MVP.md`; this report.
- Owner's untracked files untouched.

## 9. Next Steps
1. Owner: play the MVP on desktop (`--path .`) and on a phone (`export_apk.ps1 -Kind game -WorkingTree`), using the JellyPop section of `docs/MANUAL-TEST-CHECKLIST.md`.
2. Tune from that playtest (all values in `jellypop_config.gd` and `jelly_tiers.gd`).
3. Commit when asked.
4. Next increment candidates: animated merge; aiming guide with wall bounces; a mixed-size collision suite; difficulty progression.

## 10. Session Summary
The JellyPop MVP game loop is implemented on top of the unchanged Rust/GDScript soft-body solver: a bottom launcher with an aiming guide, seven tiers, same-tier merges into larger soft bodies with chain merges, combos, the Jelly Grip superpower, platforms built as static soft bodies, a danger line and launcher-jam game over, pause/restart, a persisted best score and a portrait HUD that fits any screen shape. 104 automated game checks pass with identical results on both backends, the existing suites pass, and scripted windowed play and 30-minute simulated soaks were clean. No person has played it yet, and it has not run on a phone in this session.
