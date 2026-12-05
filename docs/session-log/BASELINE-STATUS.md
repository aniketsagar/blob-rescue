# Baseline Status

**Last updated:** 2026-12-05 (SESSION-024: Blob Rescue audio. SESSION-023 and 024 committed and pushed as `c0032c8`; Blob Rescue installed on the M52 as its own app)
**Evidence tags:** [V] verified, with the session that did it · [M] measured · [R] reported earlier and not re-run · [A] assumption. Treat [V] items as [R] in later sessions until they are re-checked. History lives in `reports/`; this file describes the current state.

## 0. Summary

**The JellyPop MVP game loop exists (committed `bb10b6e`, music `5182142`; installed on the Galaxy M52; not yet played by a person):** `scenes/main/jellypop_game.tscn` is the main scene; design in `docs/architecture/JELLYPOP-MVP.md`. The Jelly Lab runs its soft-body physics in Rust (GDExtension) with the GDScript solver kept as reference and fallback; the game uses the same world. The Rust engine is merged into `main`, verified on Windows, and **validated on one Android phone (Galaxy M52 5G, Android 13)**. It is **not declared Android production ready**: screen lock, a hands-on playtest, other devices, release signing and the other platform builds are outstanding.

| Area | State |
|---|---|
| JellyPop MVP (launcher, 7 tiers, merges, chains, combo, Jelly Grip, platforms (removed in SESSION-020), danger line (replaced by max depth in SESSION-021; both on the unmerged branch `feature/wall-adhesion-depth-rule`) and jam game over, pause/restart, best score, HUD, sounds) | Implemented [V, SESSION-017]: scripted windowed session and 30-minute simulated soak clean. 118 game checks pass on both backends [V, SESSION-018] |
| Wall adhesion experiment (SESSION-019, committed `4dd2152` on the feature branch, **not merged**) | Every jelly sticks to the left and right container walls: gameplay pins wall-touching particles (inverse mass 0), no solver change; Jelly Grip unpins the jelly it holds. 169 game checks pass on both backends with identical output; 20-minute soak clean [V, SESSION-019]. Small jellies squashed against a wall can stay flattened (pins are permanent). Not played by a person |
| Open-container level (SESSION-020, committed `4dd2152` on the feature branch, **not merged**) | Platforms and lips removed; walls, floor and the launcher base remained (the base was removed in SESSION-021). 171 game checks pass on both backends with identical output [V, SESSION-020]. Every shot 6° or more off vertical sticks to a wall; 9° to 15° sticks above the danger line and ends the game (random-aim soak: games 7.7 s with adhesion against 67 s without) [M, SESSION-020]. The danger line and the base are superseded by SESSION-021 |
| Launcher platform removed, maximum-depth game over (SESSION-021, committed `4dd2152` on the feature branch, **not merged**) | No static body left. Game over when the hanging pile (wall-attached jellies off the floor) has its lowest bottom edge (`aabb.end.y`) deeper than `max_depth` = 716 px below the open top (world y 0) for 3 s; the jam rule is unchanged. 199 game checks pass on both backends with identical output [V, SESSION-021]. Random aim: games last 21 s on average, mostly ended by jellies stuck to a wall just above the floor [M, SESSION-021]. APKs exported; **not installed** (no phone connected) |
| Puzzle mode, Construction Puzzle Phase 1 steps 1 and 2 (SESSION-022, **uncommitted**) | Separate scene `scenes/main/jellypop_puzzle.tscn` (`JellyPuzzleGame` extends `JellyPopGame` through behaviour-preserving hooks; no menu; the main scene is unchanged). A static ceiling at y 100 (`PuzzleLevel`, per level) with **unlimited** ceiling adhesion (pinned in place); max-depth and jam rules configurable, off; no best score written. Game tests 199/199 with output identical to SESSION-021, puzzle tests 151/151, both backends [V, SESSION-022]. Unlimited pinning: no penetration, pins hold exactly, but hard impacts freeze the squash (worst: tier 0 at 1102 px/s, h/w 0.49, 7 of 12 pinned) [M]. An **opt-in** attachment lifecycle (pin cap + window, default off) was compared: cap 3 / window 3 recovers h/w ≥ 0.90 in 18/18 runs, caps 4 and 5 in 16/18, unlimited 8/18; capped jellies swing longer (median settle 6 to 7.7 s against 3.1 s) [M, SESSION-022 §6.3]. Per-tier caps (opt-in) on all 7 tiers: swing follows pin symmetry; cap 3 for tiers 0/2/4/6 and 4 for 1/3/5 is symmetric in 56/56 non-wall runs (median early swing 0.8 px against 8.5 for uniform cap 3); angled shots still swing 8–14 s with any cap; wall and corner shapes are decided by the unchanged wall adhesion [M, SESSION-022 §6.4]. Rotation-independent **balanced anchors** (opt-in): a ring-adjacent run of 3–4 touching particles balanced about the centroid; across 7 rotations, bias median 0.38 / max 4.34 px against 2.89 / 10.53 for the per-tier cap, no permanent hang tilt where the cap tilts 6–12°, straight-impact swing median 1.7 against 4.5 px; tier 0 needs 2–3 anchors (4 flattens it) [M, SESSION-022 §6.5]. **Default unchanged (unlimited) until the owner chooses.** **Now a two-type building sandbox** (§6.6): normal (blue, never sticks) and clinger (orange, sticks to walls and ceiling) jellies, chosen with an on-screen button or T; merging off; no game over; safety cap 300 instead of 48. Puzzle tests 151/151 on both backends; game tests identical to SESSION-021 [V, SESSION-022]. Practical limit seen in scripted runs: the bottom launcher is buried after 20–33 jellies and further shots bump [M]. Not played by a person |
| Blob Rescue prototype (SESSION-023, committed `c0032c8`) | Separate scene `scenes/main/blob_rescue.tscn` (`BlobRescueGame`): a static, damageable material-grid blob (collision via row-run static bodies, translucent threshold-shader rendering) holding 3 babies; bombs from the launcher explode on contact, lower blob health and carve permanent openings; babies fall into the safe zone; a direct hit (bomb contact, or a blast within 14 px of a baby's edge) fails the level; all rescued wins. `run_blob_tests.gd` 43/43 on both backends (identical); a launcher-only run rescued 3/3 in 19 shots [V, SESSION-023]. Physics tick 0.3 ms Rust, 14 ms GDScript [M]. Not played by a person. Design: `docs/architecture/BLOB-RESCUE-PROTOTYPE.md`. **Audio (SESSION-024, committed `c0032c8`):** own `BlobSfx` (merge game's `GameSfx` unchanged): the existing music loops through win, failure and Restart (loop end 101.9 s skips the file's trailing silence), synthesised launch, explosion, rescue, death and win sounds, independent Music/SFX toggles (on, not saved), scene-scoped `BlobRescue` limiter bus. `run_blob_tests.gd` 74/74 both backends, game tests 199/199 both backends, windowed audio check 33/33 with peak −1.0 dBFS and no clipping [V, SESSION-024]. **How the sounds sound: NOT VERIFIED** (owner to listen to `reports/SESSION-024-data/*.wav`). **On the M52:** release APK from `c0032c8` installed as `com.jellypop.blobrescue.release` (next to the game); it starts on Rust with no errors, the HUD renders, Android reports its audio player started [V, SESSION-024 §13]; hands-on play and listening on the phone NOT RUN |
| Audio | Background music from `sound/` (the only asset, a music track) plus synthesised effects; Sound On/Off saved [V, SESSION-018]. Audible output on the phone NOT VERIFIED |
| JellyPop on the Galaxy M52 | Release APK installed over the previous build, cold start clean on Rust, adb smoke test (shot, merge, pause, sound toggle, restart) passes [V, SESSION-018]. **Hands-on play NOT RUN** |
| Rust core, GDExtension, backend switch, Jelly Lab on Rust | Done [V, SESSION-014; checks re-run on the final tree in SESSION-016, section 10] |
| Parity with the GDScript solver | Windows: particle state bit-identical, `rotation` differs by under 5e-16 rad [V, SESSION-014]. ARM64 (quick set against desktop traces): particle state identical, `rotation` up to 4.4e-16 [V, SESSION-015] |
| Desktop physics tick, 16 jellies, release export | GDScript 7.9 ms, Rust 0.29 ms [M, SESSION-011] |
| Android ARM64 | **Runs on one phone** [V, SESSION-015]. In the app the Rust tick is 0.55 to 1.74 ms at 16 to 32 jellies (targets 4 and 6 ms); two 25-minute sustained runs stable under the phone's CPU cap with no errors and flat memory; adb-driven interaction and lifecycle checks pass |
| Renderer redraw invalidation (`invalidation_enabled`, epsilon 0.05 px) | Committed [V, SESSION-005 and SESSION-016]. On the phone, with the CPU capped: settled 16 jellies 70 → 120 FPS, settled 32 jellies 33 → 96 FPS, no change while a 24 or 32 jelly pile moves [M, SESSION-015 §6.5] |
| Web | No native library; the GDScript fallback runs (headless Edge) [V, SESSION-014] |
| iOS, macOS, Linux | Not built |
| Hands-on playtest; screen lock or off then resume on a phone | **NOT RUN** (`docs/MANUAL-TEST-CHECKLIST.md`). adb-driven taps are not a playtest |
| Other devices, Android versions, 16 KB-page devices, release signing, debug APKs on a device | **NOT RUN** or not set up |

Details: `docs/architecture/RUST-PHYSICS-ENGINE.md` (section 9.3 for the phone); reports `SESSION-006` to `SESSION-016`.

## 1. Project overview
JellyPop is a casual physics-based jelly merging game (Godot 4.7.2, GDScript plus a Rust physics library, GL Compatibility renderer; targets Android, iOS, Web and Windows). The code so far is a reusable 2D soft-body playground, the "Jelly Lab".

## 2. Current milestone
**JellyPop MVP** (owner brief, SESSION-017): implemented, committed, with music (SESSION-018), installed on the M52 and smoke-tested over adb; hands-on playtest on desktop and phone **pending**.
Milestone 1 (Jelly Lab) is complete apart from its own hands-on playtest.

## 3. Implementation status
| Area | Status |
|---|---|
| Project setup (480×854 portrait, `canvas_items` stretch, Compatibility renderer) | Done [V] |
| Soft-body physics (Verlet, edges, bending, area, shape matching, substeps) | Done in GDScript and Rust [V] |
| Floor and wall collisions with bounce and friction | Done [V] |
| Jelly-vs-jelly collisions | Particle contacts plus **penetration recovery** and **edge-skin contact** (SESSION-003) [V]; stacks slightly soft |
| Spawn validation (`JellyLab.spawn_random`) | Done [V] (SESSION-003): never spawns on top of a jelly; refuses when there is no space |
| Rendering (spline blob, gradient, gloss, face, blink) | Done [V] (screenshots) |
| Redraw only changed jellies | Done and tested (SESSION-005); committed with the integration |
| Mouse drag, stretch, release, fling | Done [V] (automated input events, adb drags on the phone); feel unverified |
| Keys R / Space / D / Esc / Tab and the top-bar buttons | Done [V] (buttons also on the phone, SESSION-015) |
| Debug overlay and tuning panel (13 parameters) | Done [V] |
| Backend switch (`physics=gdscript\|rust\|auto`) | Done [V] |
| Android test builds and device scripts | Done [V]: `tests/android/export_apk.ps1`, `run_on_device.ps1`, benchmark scene. Debug-signed test APKs only; no release signing, no committed export preset |
| Performance on phone | Rust tick 0.5 to 1.7 ms. Rendering is the limit for a moving pile of 24 or 32 jellies (script 11 to 20 ms per frame, 33 to 60 FPS); settled piles are cheap. See section 9 |
| Game loop (JellyPop MVP) | Done [V, SESSION-017] (`scripts/gameplay/jellypop_game.gd` and friends); no static body in the level since SESSION-021 (the walls and floor are the world bounds); game over by max depth or launcher jam [V, SESSION-021]; no solver change |
| Wall adhesion (experiment) | `scripts/gameplay/wall_adhesion.gd`, switch `JellyPopConfig.wall_adhesion_enabled` (on) [V, SESSION-019]; committed `4dd2152` on `feature/wall-adhesion-depth-rule`, not merged |
| Puzzle mode with a sticky ceiling | `scripts/gameplay/jellypop_puzzle_game.gd`, `puzzle_level.gd`, `ceiling_adhesion.gd`, `scripts/rendering/ceiling_renderer.gd` [V, SESSION-022]; unlimited pinning by default; opt-in pin cap and window, per-tier caps, balanced anchors; uncommitted |
| Best-score persistence | Done [V]: `user://jellypop_save.cfg` (`SaveData`) |
| Hands-on playtest (desktop and phone); screen lock then resume | **NOT RUN** |
| Web, iOS | Not done (Web falls back to GDScript) |

## 4. Completed features
- A jelly falls, squashes on impact (min height/width 0.47), keeps its area (≥ 0.96 of rest), rebounds and settles [V] (`tests/run_tests.gd`).
- Dragging stretches the jelly (1.26× height). It snaps back on release, and a release mid-motion flings it [V].
- Space spawns jellies at random free spots (max 16); R resets to one jelly; D toggles the debug overlay; Esc pauses [V].
- An 8-jelly pile stays finite, inside the walls and not interpenetrating (min centre distance 0.87× the radii sum) [V].
- The simulation stays stable at 15 extreme parameter settings [V].
- README, the `CLAUDE.md` workflow and this documentation system.

## 5. Partially implemented
- **Jelly-vs-jelly:** particle contacts plus penetration recovery and edge-skin contact (SESSION-003); no friction between jellies; stacks slightly soft.
- **Appearance:** parameters are exposed in the Inspector (`JellyRenderer` exports) but not in the in-game panel.
- **Recovery:** the `SoftBodyWorld.body_recovered` signal exists but nothing listens to it.

## 6. Outstanding (planned, not implemented)
- Animated merge sequence (merges are instant replacements), richer VFX/SFX, music, more levels, difficulty tuning, an aiming guide with bounces.
- XPBD solver (the architecture is prepared, but it is not implemented).
- Render interpolation for displays above 60 Hz.
- A committed Android export preset (the local `export_presets.cfg` is untracked and at Godot defaults) and release signing; Web and iOS export presets and profiling.
- Optimisations listed in `RUST-PHYSICS-ENGINE.md` section 14 and `PHYSICS-ALGORITHM-AUDIT.md` (sleeping, broad phase, cheaper state copy), only if measurements ask for them.

## 7. Architecture
See `docs/architecture/soft-body-architecture.md` and `docs/architecture/RUST-PHYSICS-ENGINE.md`. In brief:
- `SoftBodyWorld` (Node) holds the state (`SoftBody2D` bodies, RefCounted, packed arrays) and steps it on the 60 Hz physics tick, with 4 substeps and 6 iterations. The step is delegated to a backend: the GDScript reference solver or Rust through the GDExtension class `JellyPhysicsWorld`.
- Constraint classes are driven by `ConstraintSolver`, and collisions by `CollisionSolver` (GDScript reference); the Rust crate `rust/jelly_physics` mirrors them.
- `JellyRenderer` reads physics state only and redraws a jelly only when what it draws has changed.
- `JellyLab` handles input and orchestration.

## 8. Key technical decisions (details in SESSION-001, SESSION-005 and the migration plan)
- D-001-1: Verlet plus PBD-style constraints with stiffness corrected for the iteration count, structured for later XPBD.
- D-001-2: The panel's **Stiffness** slider is shape-matching firmness. Perimeter springs are "Edge stretch". Based on measured feel metrics.
- D-001-3: Weak constraints (bending, shape) run once per substep, stiff ones (edges, area) every iteration. Hot loops use packed-array aliasing.
- D-001-4: Damping acts on velocity relative to the body's mean, so falls and throws aren't slowed.
- D-001-5: The fill is drawn as a triangle fan, which never fails to triangulate.
- D-001-6: One shared `SoftBodyParams` instance for live tuning.
- D-005-1: Redraw invalidation compares against the drawn state inside the renderer, with a fixed epsilon of 0.05 px and a switch back to the old behaviour.
- Rust port: no algorithm, order or parameter changed; 32-bit vectors and 64-bit scalars as in GDScript; the GDScript solver stays as reference (`RUST-PHYSICS-MIGRATION-PLAN.md`).

## 9. Known bugs and limitations
- **Jelly tangling (fixed in SESSION-003 for the tested cases) [V]:** penetration recovery plus spawn validation. Collision suite: 35 failing checks before, 0 now. **Not covered/verified:** mixed jelly sizes, real mouse input, very stretched edges. A tangled jelly was seen once after a scripted drag at 16 jellies in the 2026-11-30 phone profiling (`ANDROID-DEBUG-RELEASE-PROFILING.md`) and has not been investigated [R].
- The feel has not been played by a human, on desktop or a phone [A: the defaults feel good].
- Stacks are slightly soft; faces rotate with the body (an art decision is pending); damping also damps rigid spin; no render interpolation; no ceiling (a hard upward fling leaves the screen and falls back); `ArenaRenderer.view_size` is hard-coded to 480×854.
- Inherited by the Rust port and deliberately unchanged: one NaN particle can spread to other jellies; rebuilding jellies while paused can leave them overlapping a wall until resumed; the engine's object count rose in a few one-off steps in long runs (not identified).
- Every tick copies all state between Godot and Rust (14 to 26% of the Rust step on desktop).
- On the phone: the back key quits the game without confirmation; a killed process restarts with fresh state (nothing is saved) [V, SESSION-015].
- **Phone CPU cap [V, SESSION-015; first found in the 2026-11-30 profiling]:** after about 8 to 11 minutes of continuous load the Galaxy M52's fast cores drop to 1.77 GHz (about 1.35x slower), with battery temperature and Android's thermal status showing nothing; it lifts within about a minute of the load stopping. Whether normal play triggers it is unknown. Compare phone numbers only within the same CPU state.
- **Performance, Rust backend on the phone [M, SESSION-015, Galaxy M52 5G, release APK, 120 Hz, one run per build]:**
  - In-app physics tick, ms (whole step): settled 0.55 / 0.81 / 1.13 and dragging 0.67 / 0.87 / 1.26 at 16 / 24 / 32 jellies at full speed; 32 jellies dragging with the CPU capped 1.74 mean (p95 2.1).
  - Frame rate with the redraw-every-frame renderer (full CPU speed): 16 jellies 87 to 90 FPS, 24: 57 to 59, 32: 43. With the invalidation renderer: settled 16 and 24: 120 (display limit), settled 32: 117; dragging 24 and 32: unchanged (60 and 43). Capped: settled 32: 33 → 96, dragging 32: 32 → 33.
  - Sustained, 16 jellies, CPU capped, 25 minutes of scripted drags and rest: 68 FPS dragging and 70 at rest (committed renderer), 82 and 120 (invalidation renderer); no errors, flat memory.
  - Rendering of a moving pile is the limit: script time 11.4 (24) and 15.8 ms (32) per frame at full speed, 16 and 20 ms capped.
  - Caveats: single runs, an A-then-B order, adb input (two of eight drag starts probably missed), frame data from about a third of each run. `reports/SESSION-015.md` §6 and §7.
- **Performance, GDScript backend (before the Rust port) [R, SESSION-004 and SESSION-005, same phone, debug builds]:** physics tick 3.7 / 7.4 / 9.4 / 11.4 / 15.8 ms for 4 / 8 / 10 / 12 / 16 jellies; 16 jellies about 7 FPS. SESSION-005's invalidation raised settled FPS (8 jellies 85 → 121, 10: 52 → 92, 12: 32 → 77, 16: 7.2 → 7.5) with no gain while a pile of 10 or more moves; USB power dropped during that run and repetitions varied by more than 10% (`reports/SESSION-005.md` §6, §11). Pixels at epsilon 0.05 against drawing every frame (RTX 3070, 2510 frames): largest channel difference 25 (1x) and 36 (2.25x) of 255; visibility has not been judged by a person. Raw data: `reports/SESSION-004-data/`, `reports/SESSION-005-data/`.
- Release against debug on the phone: physics 1.33 to 1.36x faster, rendering script 1.07 to 1.15x (`docs/architecture/ANDROID-DEBUG-RELEASE-PROFILING.md`) [R].
- Web and iOS performance is unknown.

## 10. Verification status
SESSION-022 [V] (working tree, uncommitted): `run_game_tests.gd` 199/199 on Rust and GDScript, PASS/FAIL lines identical to SESSION-021; `run_puzzle_tests.gd` 151/151 on both, identical (after the §6.6 sandbox change; game tests re-run, identical to SESSION-021); lab, render invalidation 108, native backend 57, backend 31, collision suite (full) on both backends, quick parity (52 scenarios, largest difference 4.4e-16), editor load and both scenes headless all PASS; ceiling probe runs 1 to 6 (36 + 90 + 140 + 70 + 686 + 49 runs) and the tilt probe compared on both backends (see the report §6.5.3); 9 windowed screenshots and 6 composites inspected. Not run: `cargo test`, full parity (no solver change), device, hands-on play. Details: `reports/SESSION-022.md` §6.

SESSION-021 [V] (run on the working tree; the same code was then committed as `4dd2152`): `run_game_tests.gd` 199/199 on Rust and GDScript, output identical; lab, render invalidation 108, native backend 57, backend 31, collision suite (full) on both backends, quick parity PASS (largest difference 4.4e-16, `rotation`); editor load and main scene headless clean; windowed run without script errors (the ObjectDB-leak warning at exit was already there before); windowed screenshots inspected; 3-minute random-aim soak identical on both backends; debug and release game APKs exported (alignment, signature PASS). Not run: install on the M52 (no device attached), `cargo test`, full parity, hands-on play. Details: `reports/SESSION-021.md` §6.

SESSION-020 [V] (run on the working tree; later committed in `4dd2152`): `run_game_tests.gd` 171/171 on Rust and GDScript, output identical; lab 43, render invalidation 108, native backend 57, backend 31, collision quick 40 on each backend, quick parity PASS; editor load, main scene headless and windowed (Rust) without script errors (an intermittent ObjectDB-leak warning at exit also occurs on `3293ee8`); 3-minute soak per mode identical on both backends; debug and release game APKs exported (alignment, signature PASS). Not run: install and launch on the M52 (no device attached), `cargo test`, full parity, full collision suite, hands-on play. Details: `reports/SESSION-020.md` §6.

SESSION-019 [V] (run on the working tree; later committed in `4dd2152`): `run_game_tests.gd` 169/169 on Rust and GDScript, output identical; lab 43, render invalidation 108, native backend 57, backend 31, collision quick on both backends 40 each, quick parity PASS; editor load and main scene headless clean; adhesion probes and a 20-minute simulated soak per mode (adhesion on and off) with 0 invariant violations, and a 3-minute soak with identical results on both backends. Not run: `cargo test`, full parity, full collision suite (no solver change), any windowed or phone run. Details: `reports/SESSION-019.md` §6.

SESSION-018 [V]: before committing, the SESSION-017 suite re-run (game 104/104 both backends, lab, render, backends, collision full on Rust); after the audio change `run_game_tests.gd` 118/118 on both backends (identical), lab and backend suites PASS, quick parity PASS; windowed WASAPI probe of music start, pause, resume, stop, restart; release APK from `5182142` exported (alignment, signature, arm64 only, music included), installed with `adb install -r` (data kept), launched cleanly on Rust, adb smoke test passed. Details: `reports/SESSION-018.md` §6.

SESSION-017 (working tree, Windows 11, RTX 3070) [V]: `run_game_tests.gd` PASS 104/104 on Rust and GDScript (identical output); `run_tests.gd` 43/43, render invalidation 108, native backend 57, backend 31, collision quick (GDScript) 40 and full (Rust) 95 all PASS; import, editor load and main scene headless clean. Quick parity PASS (52 scenarios, largest difference 4.4e-16); Android debug and release APKs of the game export cleanly (not installed: no device attached). Details: `reports/SESSION-017.md` §6.

Integration (SESSION-016):
Final tree of the integration (SESSION-016), Windows 11, RTX 3070, Godot 4.7.2 [V]:

| Check | Result |
|---|---|
| `cargo fmt --all --check`, `cargo clippy --all-targets -- -D warnings` | PASS |
| `cargo test` | PASS, 58 tests |
| `tests/run_tests.gd` | PASS, 43/43 |
| `tests/run_native_backend_tests.gd` | PASS, 57 checks |
| `tests/run_backend_tests.gd` | PASS, 31 checks |
| `tests/run_render_invalidation_tests.gd` | PASS, 108 checks |
| `--import`, `--editor --quit`, main scene 300 frames headless (Rust backend) | PASS, no errors |
| `tests/parity/run_parity.ps1 -Quick` | PASS: 52 scenarios, 26,458 ticks, 0 structural mismatches, largest difference 4.4e-16; the negative control is detected |
| `tests/run_collision_tests.gd`, quick on GDScript | PASS, 40 checks |
| `tests/run_collision_tests.gd`, full on Rust | PASS, 95 checks |
| `tests/run_render_pixel_tests.gd` (windowed, 1x, original renderer from `6aba44a`), GDScript and Rust backends | PASS on both: 2,512 frames; epsilon 0 and the original renderer byte-identical to the reference on all 2,510 compared frames; the stale control is detected; no frame over 32 levels at the shipped epsilon (0.05). A first Rust-backend run stalled after its first scenario (killed after 52 minutes) and did not reproduce in two later runs; cause not established |

Earlier results still current [R]: full parity (79 scenarios, 64,450 ticks), the collision suite identical on both backends, and 60-minute soaks (Rust) and 45-minute soaks (GDScript), all SESSION-014 from a fresh clone; the pixel test at 2.25x and the invalidation mutation checks, SESSION-005 §11.

Device, Galaxy M52 5G (SESSION-015, `reports/SESSION-015.md`) [V]:

| Check | Result |
|---|---|
| ARM64 parity, quick set, standalone benchmark and 600 s soak | PASS |
| Committed benchmark APK, 2 rounds | PASS, 0 failures; all 48 Rust-against-GDScript state hashes equal |
| Sustained load, 25 min, committed game and working-tree game | PASS, both |
| Interaction and lifecycle (adb): buttons, drag, home and resume, shade, recents, 90 s background, kill, back key | PASS on both builds |
| Screen lock or off then resume | **NOT RUN** |
| Hands-on playtest, mouse and touch (feel) | **NOT RUN** |
| Debug APKs on a device; other devices; release-signed build | **NOT RUN** |
| iOS / Web native | NOT RUN |

Older checks [R]: collision suite on the old behaviour (`-- recovery=0 spawnlegacy`, SESSION-003) 35 checks FAIL, limiter alone (SESSION-002) 27 FAIL; grab limiter 300 px jump 42 → 9 ticks; `capture_screens.gd` 11 screenshots inspected; physics cost, profiling-tool and M52 profile runs (SESSION-003, SESSION-004).

## 11. Git status and latest checkpoint
- `main` tracks `origin/main` (`git@github.com:aniketsagar/soft-body-exp.git`). The integration (SESSION-016) fast-forwarded `main` from `6aba44a` over the nine migration commits and the SESSION-015/016 commits; `feature/rust-physics-engine` points at the same commit. `git log` gives the current hash.
- `.godot/`, `rust/target/`, `bin/windows/` and `bin/android/` are ignored. `*.uid` and `icon.svg.import` are committed with the sources.
- Left uncommitted and untouched in the working tree: `session-info.md`, `export_presets.cfg`, `rust-migration.md`, `images/tangled-1.png` and the generated `images/*.import` files.
- SESSION-017 committed as `bb10b6e`, the audio as `5182142`, the `export_apk.ps1` fix (copies `sound/` into the export) with the SESSION-018 report and status as `73dc9a2`, the status correction as `132149e`, and the SESSION-018 handover; all pushed to `origin/main`.
- SESSION-019 (wall adhesion), SESSION-020 (open container) and SESSION-021 (no launcher platform, max-depth game over), plus `docs/architecture/CONSTRUCTION-PUZZLE-PLAN.md`, are committed as `4dd2152` on `feature/wall-adhesion-depth-rule` (pushed, **not merged into `main`**): `wall_adhesion.gd` (new), `jellypop_game.gd`, `jellypop_config.gd`, `jellypop_level.gd`, `level_renderer.gd`, `game_effects.gd`, `game_hud.gd`, `run_game_tests.gd`, `JELLYPOP-MVP.md`, `MANUAL-TEST-CHECKLIST.md`, `README.md`, `HANDOVER.md`, this file, and `reports/SESSION-019.md` to `SESSION-021.md` with their `-data/` folders.
- SESSION-022 (puzzle mode, ceiling, probe) is **uncommitted** on that branch: hooks in `jellypop_game.gd`, one condition in `game_effects.gd`, new puzzle scripts, scene and tests, docs, and `reports/SESSION-022.md` with its `-data/` folder. The owner's uncommitted `HANDOVER.md` edit is kept as it was.
- Build the native library before using the Rust backend: `pwsh rust/build.ps1`.

## 12. Immediate next steps
0. Connect the M52 and install the SESSION-021 APK (`build/jellypop-game-3293ee8-wt-depth-rule/apk/`, `adb install -r`), launch, check logcat. Owner: play it (checklist G1 to G20); tune `max_depth` and `floor_contact_tolerance` (near-floor wall jellies end most games, `reports/SESSION-021.md` §7); decide whether to keep wall adhesion and the base-less open container, and whether flattened small jellies need a remedy (`reports/SESSION-019.md` §7); commit when asked.
1. Owner: play the installed build on the M52 with sound on (`docs/MANUAL-TEST-CHECKLIST.md`, G1 to G19), including the screen-lock test and the back key.
2. Tune gameplay and volumes from the playtest (`jellypop_config.gd`, `jelly_tiers.gd`, `GameSfx.MUSIC_VOLUME_DB`).
3. Owner: decide on other devices, a release-signed build, and whether Web or iOS are first-release platforms.
4. Puzzle sandbox (SESSION-022 §6.6): **next is the owner's hands-on play** to see what structures the two jelly types allow; the buried launcher is the first known limit. Earlier: Construction puzzle Phase 1 steps 1 and 2 done (SESSION-022). **Next: the owner chooses a ceiling configuration** from the comparison (`reports/SESSION-022.md` §6.3 to §6.5; recommended: balanced anchors, 2–3 for tier 0 and 3–4 for tiers 1–6, which needs a per-tier anchor range not yet implemented), then it becomes the scene default; owner decisions on merges at the ceiling and the HUD best score in puzzle mode. Phase 2 (hex grid) designed only.
5. Candidates: animated merges; a mixed-size collision suite (the game uses mixed sizes; only the game tests and soaks cover them).
