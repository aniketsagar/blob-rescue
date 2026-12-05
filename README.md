# JellyPop

A casual 2D soft-body physics merge puzzle in **Godot 4.7.2 / GDScript**, with the physics solver also ported to **Rust**. Jellies are real deformable geometry (particles + constraints). They are not rigid circles with squash-and-stretch animation.

The project has two scenes:

- **JellyPop MVP** (`scenes/main/jellypop_game.tscn`, the main scene): the first playable game loop. Shoot jellies up from a launcher, merge equal tiers, build combos, and use **Jelly Grip** to drag jellies together. Design and code: `docs/architecture/JELLYPOP-MVP.md`.
- **Jelly Lab** (`scenes/main/jelly_lab.tscn`): the physics sandbox the game is built on.
- **Blob Rescue prototype** (`scenes/main/blob_rescue.tscn`, not reachable from the game): shoot explosive jellies to blast openings in a big translucent blob and rescue the baby jellies inside without hitting them. Music and SFX toggles in its top bar (on at start, not saved). See `docs/architecture/BLOB-RESCUE-PROTOTYPE.md`.
- **Puzzle sandbox, in development** (`scenes/main/jellypop_puzzle.tscn`, not reachable from the game): shoot two kinds of jellies into a closed box: **Normal** (blue, never sticks) and **Clinger** (orange, sticks to the walls and the ceiling). Tap the button at the top, or press **T**, to choose the type of the next shot. No merging, no game over, no score; restart from the pause menu (or R).

Portrait 480×854 design view (the game fills any screen shape), GL Compatibility renderer (targets Android, iOS, Web and Windows).

## Open and run

1. Godot 4.7.2: `E:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe`.
2. **Project Manager → Import →** select `project.godot` in this folder, then press **F5** to run the game. To run the lab, open `scenes/main/jelly_lab.tscn` and press **F6**.
3. Build the native physics library once (`pwsh rust/build.ps1`), or the game runs on the slower GDScript solver.

Command line:

```powershell
$godot = "E:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"
& $godot --path .                                   # run the game
& $godot --path . res://scenes/main/jelly_lab.tscn  # run the Jelly Lab
& $godot --path . res://scenes/main/jellypop_puzzle.tscn  # run the puzzle mode (in development)
& $godot --path . res://scenes/main/blob_rescue.tscn  # run the Blob Rescue prototype
& $godot --path . --editor                          # open the editor
& $godot --path . -- physics=gdscript               # force the GDScript solver (also physics=rust)
```

## How to play (JellyPop MVP)

| Input | Action |
|---|---|
| Press and drag in the play area (mouse or touch) | Aim; a dotted guide shows the flight path |
| Release | Shoot the loaded jelly (the bottom bar shows the next one) |
| **GRIP** button (or G) when the meter is full | Start Jelly Grip: for 8 s or 3 drags, press on a jelly and drag it; shooting is off meanwhile |
| **II** button, Esc, P or Android back | Pause / resume |
| **Sound** button on the pause screen | Music and sound effects on or off (saved) |
| R | Restart |
| Space | Shoot at the current aim |

- Two jellies of the same tier that touch merge into the next tier (7 tiers: Berry, Tangerine, Lemon, Lime, Sky, Grape, Royal). Two Royals pop for a bonus.
- Merges within 2 s of each other build a **combo**, which multiplies the score and charges Jelly Grip faster.
- If the launch spot is covered, shooting **bumps** the covering jelly away instead.
- Jellies stick to the side walls (wall adhesion experiment). **Game over** if a jelly stuck to a wall (and not resting on the floor) hangs with its bottom edge below the red dashed max-depth line for 3 s, or the launcher stays blocked for 4 s. The line is `max_depth` (716 px) below the open top of the container; see `docs/architecture/JELLYPOP-MVP.md`. The best score is saved.

## Jelly Lab controls

| Input | Action |
|---|---|
| Mouse / touch drag | Grab a jelly, stretch it; release to snap back. Release while moving to fling it |
| Space | Spawn another jelly (max 16) |
| R | Reset to a single jelly |
| D | Toggle physics debug overlay |
| Esc | Pause / resume |
| Tab | Expand / collapse the physics panel |

The top bar has the same actions as buttons, plus **Physics ▸**, which opens the tuning panel.

## Project layout

```
project.godot
scenes/
  main/jellypop_game.tscn    The game (main scene): world, level, jellies, launcher, effects, sound, HUD
  main/jelly_lab.tscn        Lab scene: camera, world, arena, jellies, debug draw, UI
  main/jellypop_puzzle.tscn  Puzzle mode (in development): the game's nodes plus a sticky ceiling
  jelly/jelly.tscn           One jelly: JellyController + JellyRenderer
sound/                       Background music track (MP3, looped by the game)
scripts/
  physics/                   Pure simulation, no Nodes except SoftBodyWorld
    soft_body_params.gd      SoftBodyParams: material Resource shared by jellies
    soft_body_2d.gd          SoftBody2D: particle arrays, rest shape, constraints
    verlet_integrator.gd     Position Verlet + internal damping
    distance_constraint.gd   Batched distance constraints (edges and bending)
    area_constraint.gd       Area preservation ("pressure")
    shape_match_constraint.gd  Rotation-aware shape matching (firmness)
    constraint_solver.gd     Iteration/substep orchestration, stiffness conversion
    collision_solver.gd      Boundaries + jelly-vs-jelly contacts
    grab_constraint.gd       Pointer drag constraint
    soft_body_world.gd       SoftBodyWorld: steps all bodies on the fixed tick
  gameplay/
    jelly_controller.gd      Owns one body, registers it, binds the renderer; tier and merge state
    jelly_lab.gd             Lab: spawning, reset, input, HUD
    jellypop_game.gd         Game: launcher, merges, score, combo, Jelly Grip, max-depth and jam game over, input
    jelly_tiers.gd           The tier table (colour, size, physics material, score)
    jellypop_config.gd       Every tunable of the game loop
    jellypop_level.gd        Bounds (open container, depth reference), launch point
    merge_rules.gd           Which jellies merge after a step
    combo_tracker.gd, jelly_grip.gd, save_data.gd
  rendering/
    jelly_renderer.gd        Smooth glossy blob with a face
    physics_debug_draw.gd    Debug overlay
    arena_renderer.gd        Lab background, floor, walls
    level_renderer.gd, launcher_renderer.gd, game_effects.gd, jelly_icon.gd   Game drawing
  audio/
    game_sfx.gd              Background music (sound/) and synthesised sound effects
    blob_sfx.gd              Blob Rescue audio: music, five synthesised effects, limiter bus
  ui/
    debug_panel.gd           Physics tuning panel (built in code)
    game_hud.gd              Game interface (built in code)
rust/                        Rust workspace: solver, GDExtension adapter, benchmarks
bin/                         jelly_physics.gdextension (the libraries are built, not committed)
tests/
  run_tests.gd               Headless behavioural tests of the lab (pass/fail, exit code)
  run_game_tests.gd          Headless tests of the JellyPop game loop
  run_*_tests.gd             Collision, backend, native-extension and render-invalidation suites
  parity/                    GDScript-versus-Rust parity traces and replay
  android/                   Device scripts: APK export, on-device runner, benchmark scene
  capture_screens.gd         Windowed run that saves screenshots
  tune_sweep.gd              Parameter sweep -> feel metrics
  profile_*.gd, device_profile.*  Profiling tools (desktop and phone)
```

## How the physics works

Each jelly is a **closed ring of N particles** (default 20). Each particle stores position, previous position and inverse mass. All particles share one collision radius, chosen so neighbouring particles just touch. State is held in packed arrays allocated once per build, so the step itself doesn't allocate.

**Fixed timestep.** `SoftBodyWorld` steps in `_physics_process` (60 Hz). Each tick is split into **substeps** (default 4, so 240 Hz). Per substep:

1. **Verlet integration:** `x_new = x + (x − x_prev) + g·dt²`. Damping acts only on each particle's velocity *relative to the body's mean velocity*, so it calms wobble without slowing falls or throws. Per-substep movement is clamped to one particle radius, which prevents tunnelling and blow-ups.
2. **Boundary response:** particles past the floor or walls are projected back, and their implicit velocity is reflected with *elasticity* and reduced by *friction*. Contacts slower than a small threshold get no bounce, so resting jellies don't jitter.
3. **Soft constraints, once per substep:** bending ("skip-one" springs `i↔i+2`) and **shape matching**. Shape matching pulls particles weakly toward the rest shape, rotated by the best-fit rotation `θ = atan2(Σ q×p, Σ q·p)`. It adds no net force or torque. This is the main **firmness** control, and it also stops the ring tangling under extreme drags.
4. **Solver iterations** (default 6) of the stiff constraints, which use Gauss–Seidel PBD:
   - **Edges** `i↔i+1`: distance constraints.
   - **Area:** `C = A − A_rest·pressure`, with the shoelace-formula gradient `∇ᵢA = ½(y₊ − y₋, x₋ − x₊)`. The jelly bulges sideways when squashed instead of collapsing.
   - **Pointer grab** (if dragging) and boundary projection.
5. **Jelly-vs-jelly:** particle-vs-particle circle contacts between bodies, AABB-culled and weighted by inverse mass.

Stiffness values are per substep and are converted to per-iteration values with `k_iter = 1 − (1 − k)^(1/iterations)`. This makes the material feel roughly independent of the iteration count. Non-finite state (NaN/INF) is detected each tick, and the body is rebuilt instead of corrupting the simulation.

**XPBD-ready.** Constraints are separate solver classes behind `ConstraintSolver`. Migrating means replacing `k_iter` with compliance (`α/dt²`) plus per-constraint accumulated λ inside those classes. The data model, world loop and callers stay the same.

## Rendering

`JellyRenderer` only reads particle positions. A jelly is redrawn only when something it draws has changed by more than 0.05 px (`invalidation_enabled = false` redraws every frame; see `docs/architecture/soft-body-architecture.md`). Per redraw:

1. **Hull:** particles are pushed outward along vertex normals by the particle radius, so the visible edge matches the collision edge.
2. **Smooth outline:** a closed **Catmull-Rom spline**, 5 samples per segment, so no polygon edges are visible.
3. **Fill:** a triangle fan from the centroid with per-vertex colours: light core, lit top rim, darker bottom rim. This gives a soft gradient. A fan can't fail to triangulate even when an extreme drag self-intersects the outline.
4. **Finish:** an inner glass rim, outline, a fixed upper-left specular highlight and dot, faint bounce light, and a face. The eyes, blush and mouth follow body rotation and squash, and the eyes blink.

Tweak per jelly on the `Renderer` node in `scenes/jelly/jelly.tscn` (Inspector): `base_color`, `highlight_intensity`, `opacity`, `outline_thickness`, `eye_size`, `show_face`, `samples_per_segment`. The lab assigns colours from a palette in `jelly_lab.gd`.

## Tuning physics parameters

In game: **Physics ▸** (or **Tab**) opens the panel. Every change is live. *Particles* rebuilds the jellies in place, and **Defaults** restores everything.

| Parameter | Where | Effect |
|---|---|---|
| Gravity | world | px/s² downward |
| Stiffness | material | **Overall firmness** (shape matching). 0 = very floppy, 0.2 = rubbery |
| Edge stretch | material | Perimeter springs; keeps particles evenly spaced |
| Bending | material | Resists sharp corners/folds |
| Area (pressure) | material | How firmly the enclosed area is kept |
| Inflate | material | Target area multiplier |
| Damping | material | Wobble decay per second (doesn't slow falls) |
| Elasticity | material | Bounce off floor/walls |
| Friction | material | Sliding resistance on floor/walls |
| Mass | material | Affects jelly-vs-jelly pushes and drag lag (gravity is mass-independent) |
| Particles | material | Ring resolution (8–40); cost scales linearly |
| Iterations / Substeps | world | Accuracy vs. cost |

In code, defaults live in `scripts/physics/soft_body_params.gd` (material) and the exported variables of `SoftBodyWorld` (`World` node in `jelly_lab.tscn`).

The sweep (`tests/tune_sweep.gd`) showed that edge stiffness barely changes squash or stretch, while shape-matching stiffness does. That's why the panel's **Stiffness** maps to shape matching.

## Debug visualisation

Press **D** or the **Debug** button to show particles with their collision radii, particle indices, perimeter constraints (green) and bending constraints (blue), AABBs, centroid and rotation axis, contact points (red) and the grab target. The HUD shows FPS, jelly count and physics cost per tick.

## Physics backends

The Jelly Lab runs its physics in Rust when the native library has been built, and otherwise in GDScript. The line at the bottom of the screen shows which: `(rust)` or `(gdscript)`.

Build the library (needs Rust 1.94 or later and the Visual Studio C++ tools):

```powershell
pwsh rust/build.ps1
& $godot --headless --path . --import
```

Without it the game still works, after logging a "dynamic library not found" error at start.

To force a backend, run `& $godot --path . -- physics=gdscript` (or `rust`), or set the project setting `jellypop/physics/backend`.

- **Android:** `pwsh rust/build.ps1 -Android -NdkHome <ndk folder>`, then `pwsh tests/android/export_apk.ps1 -Kind game -OutDir <empty folder>` for debug-signed test APKs (`-Kind blob` for the Blob Rescue prototype as its own app, `com.jellypop.blobrescue`), and `tests/android/run_on_device.ps1` to run them on a phone. See `docs/architecture/ANDROID-TOOLCHAIN.md`. **Validated on one phone** (Galaxy M52 5G, Android 13, SESSION-015): parity, speed, 25-minute sustained runs and adb-driven lifecycle checks pass. **Not covered:** screen lock, a hands-on playtest, other devices and Android versions, release signing.
- **Web:** there is no native library, so GDScript runs. Exclude `bin/*` in the Web export preset to avoid load errors.
- **iOS, macOS, Linux:** the native library hasn't been built.

## Tests

```powershell
$godot = "E:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"
& $godot --headless --path . --import                                  # first time: register classes
& $godot --headless --path . --script res://tests/run_tests.gd         # 43 checks, exit code 0/1
& $godot --headless --path . --script res://tests/run_game_tests.gd    # JellyPop game loop, 199 checks, exit code 0/1 (add -- physics=gdscript or rust)
& $godot --headless --path . --script res://tests/run_puzzle_tests.gd  # puzzle mode (ceiling), exit code 0/1 (add -- physics=gdscript or rust)
& $godot --headless --path . --script res://tests/run_blob_tests.gd    # Blob Rescue prototype, exit code 0/1 (add -- physics=gdscript or rust)
& $godot --path . --script res://tests/run_blob_audio_check.gd -- <out_dir>   # Blob Rescue audio, windowed, needs an audio device; exit code 0/1
& $godot --headless --path . --script res://tests/ceiling_probe.gd     # ceiling deformation measurements (add -- out=<dir> for time series)
cargo test --manifest-path rust/Cargo.toml                             # Rust physics core
& $godot --headless --path . --script res://tests/run_native_backend_tests.gd   # native extension (build it first)
& $godot --headless --path . --script res://tests/run_backend_tests.gd          # both backends in the Jelly Lab
pwsh tests/parity/run_parity.ps1                                       # GDScript against Rust
& $godot --headless --path . --script res://tests/run_render_invalidation_tests.gd   # redraw invalidation, 108 checks, exit code 0/1
& $godot --path . --fixed-fps 60 --script res://tests/run_render_pixel_tests.gd -- C:\tmp\pixels   # windowed pixel comparison; options in the script header
& $godot --headless --path . --script res://tests/run_collision_tests.gd   # jelly-vs-jelly interpenetration suite (~9 min; add -- quick for ~1.5 min; add -- physics=rust or gdscript)
& $godot --path . --script res://tests/capture_collision_evidence.gd -- C:\tmp\shots   # before/after screenshots of the pile fix (windowed)
& $godot --path . --script res://tests/capture_screens.gd -- C:\tmp\shots   # windowed screenshots
& $godot --headless --path . --script res://tests/tune_sweep.gd
& $godot --headless --path . --script res://tests/profile_physics.gd
```

`run_tests.gd` instances the real scene, steps the world deterministically and drives it with real input events. It covers:

- fall, impact squash, area preservation, rebound and settling
- drag, stretch, release, snap-back and fling
- the R, Space, D and Esc keys
- an 8-jelly pile
- stability at 15 extreme parameter settings
- a performance budget

## Known limitations

- **Feel isn't playtested yet.** Neither the game nor the lab has been played by a person, on desktop or a phone. The game's tuning (launch speed, gravity, tiers, combo window, grip, max depth and game-over times) comes from scripted play and screenshots.
- **JellyPop MVP:** one fixed level; one music track; effect sounds are simple synthesised tones (no effect recordings exist), and collisions are silent; no tutorial beyond a one-line hint; the shot sequence uses only the three smallest tiers; game difficulty is untuned (scripted random play lasts about 1 to 2 minutes). Android back pauses instead of quitting.
- **Jelly-vs-jelly** uses particle contacts, edge-skin contacts and penetration recovery (a particle that gets inside another jelly is pushed out), once per substep. Stacks are slightly soft (centres can come to ~0.87 × the radii sum). There's no friction between jellies. Mixed jelly sizes and real mouse or touch input are not covered by the collision suite.
- **Faces rotate with the body**, so a rolled jelly looks sideways. This is physically faithful; keeping faces upright would be an art decision.
- **Damping** also damps rigid spin, so rolling jellies stop turning fairly quickly.
- **No render interpolation:** rendering shows the latest 60 Hz physics state, which may look slightly steppy on 120 Hz+ displays.
- **Performance:** on a desktop one physics tick for 16 jellies takes about 0.3 ms with the Rust backend and about 8 ms with GDScript. On the Galaxy M52 the Rust tick is 0.4 to 1.7 ms for 16 to 32 jellies (GDScript: 11 to 38 ms). Rendering is now the limit: settled piles redraw almost nothing, but a moving pile of 24 or 32 jellies costs 11 to 20 ms of script per frame. The phone limits its fast cores to 1.77 GHz after about 8 to 11 minutes of continuous load, which slows everything by about a third. Web runs GDScript.
- The play area has walls and a floor but no ceiling. A hard fling upward leaves the screen and falls back.

## Development documentation

- `CLAUDE.md`: environment, commands and the session-management rules for Claude Code.
- `docs/session-log/BASELINE-STATUS.md`: the current project state. Start here.
- `docs/session-log/reports/`: per-session history (append-only).
- `docs/architecture/soft-body-architecture.md`: how the physics, rendering and input fit together.
- `docs/architecture/JELLYPOP-MVP.md`: the game loop on top of the physics.
- `docs/architecture/RUST-PHYSICS-ENGINE.md`: the Rust solver, backends, builds, platforms and rollback.
- `docs/AI-ASSISTED-DEVELOPMENT-AND-VERIFICATION.md`: workflow and verification standards.

## Next milestones

1. **Playtest pass:** play the MVP on desktop and a real phone; tune launch, gravity, tiers, combo, grip and the max depth; decide face orientation.
2. **Merge polish:** an animated merge (compress → absorb → expand → wobble) instead of the instant replacement; better sounds and effects.
3. **Collision upgrade:** jelly friction and mixed-size collision tests for stable tall stacks (penetration push-out is done).
4. **Drop mechanic and container:** a Suika-style aim-and-drop over a cup, plus a game-over line.
5. **Platform checks:** a hands-on phone playtest, Web and iOS exports, release signing, then the XPBD migration if stiffness/stacking demands it. (Android test APKs and phone profiling exist: SESSION-004, 005, 015.)
