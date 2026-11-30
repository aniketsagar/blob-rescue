# Parameters Reference

Every tunable value in the Jelly Lab: what it does, its default and range, and **where the code that controls it lives**.

**Evidence:** [V] for this document means read directly from the source on 2026-11-23 (file and line references below). Nothing here was run or measured in this session. Feel descriptions ("barely changes squash") are [R] from SESSION-001 (`tests/tune_sweep.gd`). Line numbers drift; use the function names to find things.

## How parameters flow

```
SoftBodyParams (Resource, one shared instance)   <- JellyLab.params
  ├─ read by SoftBody2D.build()          (structural: particle_count, radius)
  ├─ read by SoftBody2D.update_mass()    (mass)
  ├─ read each substep by ConstraintSolver / VerletIntegrator / CollisionSolver
  └─ edited live by DebugPanel sliders

SoftBodyWorld (Node)                              <- JellyLab.world
  └─ gravity, iterations, substeps, bounds, paused  (also edited by DebugPanel)
```

- **One `SoftBodyParams` instance is shared by all jellies** (`jelly_lab.gd`, `var params := SoftBodyParams.new()`, passed to each `JellyController.setup`). A change affects every jelly immediately.
- **Structural** parameters (`particle_count`, `radius`) only take effect after `SoftBody2D.build()`. The panel calls `JellyLab.rebuild_all()` for `particle_count`. `radius` has no panel slider, so changing it in code needs `rebuild_all()` too.
- **Mass** is applied by `SoftBody2D.update_mass()` (the panel calls `JellyLab.refresh_masses()`).
- All other material parameters are read every substep, so they are live without a rebuild.

## 1. Material parameters: `SoftBodyParams`

Defined in `scripts/physics/soft_body_params.gd`. "Panel range" is the slider range in `scripts/ui/debug_panel.gd` (`_build_ui`); it is narrower than the `@export_range` in some cases.

| Parameter | Default | Export range | Panel slider | What it does | Where it is consumed |
|---|---|---|---|---|---|
| `particle_count` | 20 | 6–64 | "Particles" 8–40 (rebuild) | Number of particles on the boundary ring. More = smoother and costlier. | `SoftBody2D.build()` (`soft_body_2d.gd`, clamps to ≥ 6) |
| `radius` | 54.0 px | 10–200 | none (Inspector / code only) | Outer visual radius: ring radius + particle radius. Also the spawn margin. | `SoftBody2D.build()` computes `ring_radius = radius / (1 + π/n)` and `particle_radius`; `JellyLab.spawn_random` uses it as the free-spot margin |
| `mass` | 1.0 | 0.1–20 | "Mass" 0.2–10 (mass) | Total mass, split evenly over particles (`inv_mass = n / mass`). Gravity ignores mass. Mass affects jelly-vs-jelly pushes and how hard the pointer can drag. | `SoftBody2D.update_mass()`; `GrabConstraint.solve` (`strength / sqrt(mass)`); `CollisionSolver.solve_body_pair` (via `inv_masses`) |
| `stiffness` | 0.015 | 0–0.5 | "Stiffness" 0–0.2 | **Firmness**: per-substep pull toward the rotated rest shape (shape matching). The main jelly-vs-rubber control. | `ConstraintSolver.solve_substep` → `ShapeMatchConstraint.solve` |
| `edge_stiffness` | 0.35 | 0–1 | "Edge stretch" 0.02–1 | Perimeter spring stiffness. Keeps particles evenly spaced. Corrected for iteration count. | `ConstraintSolver.solve_iteration` → `DistanceConstraint.solve` (edges) |
| `bending_stiffness` | 0.12 | 0–1 | "Bending" 0–1 | "Skip one" edges resisting sharp corners and folding. Applied once per substep. | `ConstraintSolver.solve_substep` → `DistanceConstraint.solve` (bend) |
| `area_stiffness` | 0.5 | 0–1 | "Area (pressure)" 0–1 | How strongly the enclosed area is held at its target. Corrected for iteration count. | `ConstraintSolver.solve_iteration` → `AreaConstraint.solve` |
| `pressure` | 1.0 | 0.5–1.5 | "Inflate" 0.6–1.4 | Target area multiplier. 1 = rest area, >1 inflates, <1 deflates. | `ConstraintSolver.solve_iteration` (passed to `AreaConstraint.solve`) |
| `damping` | 1.2 /s | 0–10 | "Damping" 0–8 | Damps wobble *relative to the body's mean velocity*, so falls and throws are not slowed (but rigid spin is). | `VerletIntegrator.integrate` (`internal_keep = 1 - damping·dt`) |
| `elasticity` | 0.35 | 0–1 | "Elasticity" 0–1 | Restitution against floor and walls. Zero below `REST_SPEED`. | `CollisionSolver.resolve_bounds_with_response` → `_reflect` |
| `friction` | 0.06 | 0–1 | "Friction" 0–1 | Fraction of tangential velocity removed per boundary contact substep. | `CollisionSolver.resolve_bounds_with_response` (`tangent_keep = 1 - friction`) |

`SoftBodyParams.copy_from()` copies every field; the panel's **Defaults** button uses it. **If you add a parameter, add it to `copy_from` as well**, or Defaults will not reset it.

All constraint dispatch is in `scripts/physics/constraint_solver.gd`:
- `solve_iteration(body, iterations)` runs `iterations` times per substep for the stiff constraints: edges and area.
- `solve_substep(body)` runs once per substep for the weak ones: bending and shape matching.
- `iteration_stiffness(k, iterations) = 1 - (1 - k)^(1/iterations)` makes `edge_stiffness` and `area_stiffness` independent of the iteration count. Bending and shape matching are not converted, since they run once per substep.

## 2. World parameters: `SoftBodyWorld`

Defined as exports in `scripts/physics/soft_body_world.gd`. They live on the world, not on `SoftBodyParams`, and the panel edits them through the `world` object.

| Parameter | Default | Export range | Panel slider | What it does | Where it is consumed |
|---|---|---|---|---|---|
| `gravity` | 1400 px/s² | 0–5000 | "Gravity" 0–4000 | Downward acceleration. | `SoftBodyWorld.step` builds the vector and passes it to `VerletIntegrator.integrate` |
| `iterations` | 6 | 1–30 | "Iterations" 1–20 | Solver passes per substep for edges, area, pointer drag and bounds projection. | `SoftBodyWorld.step` (inner loop); also `GrabConstraint.solve` |
| `substeps` | 4 | 1–8 | "Substeps" 1–8 | Splits each 60 Hz tick into `substeps` integration steps (`h = dt / substeps`). More = stabler and costlier. | `SoftBodyWorld.step` |
| `bounds` | `Rect2(14, -4000, 452, 4778)` | n/a | none | Playfield: walls at x = 14 and 466, floor at y = 778, open top (to y = -4000). | `CollisionSolver.resolve_bounds_with_response`, `project_bounds`; `SoftBodyWorld._recover` |
| `recovery_cap_factor` | 1.0 | 0–2 | none (code / Inspector) | Largest correction per embedded particle per recovery call, in particle radii of the moved body (`cap = particle_radius × factor`, about 7.3 px at the defaults). 0 disables penetration recovery (the pre-Step-3 behaviour, used for A/B tests). Measured: 0.25 and 0.5 left embeds; 1.0 with 2 recovery passes passes the suite; 2.0 also did but corrects more per substep. | `SoftBodyWorld.step` passes it to `CollisionSolver.recover_embedded` |
| `contact_passes` | 1 | 1–4 | none | Full jelly-vs-jelly contact passes (`solve_body_pair`, then recovery) per substep. 2 improved results about as much as extra recovery passes but cost about +45% on the 10-jelly tick, so it is not used. | `SoftBodyWorld.step` |
| `recovery_passes` | 2 | 1–4 | none | Maximum recovery rounds after each contact pass; a further round runs only while the previous one recovered a particle, so the steady-state cost is that of one round. | `SoftBodyWorld.step` |
| `shell_target_factor` | 1.0 | 0–1 | none | Edge-skin contact: a particle outside another outline but nearer to its edge than this fraction of the contact distance `ra + rb` is pushed away (see architecture doc). 0 disables. Measured: 0.6 left stuck crossings; 0.85 failed one speed check; 1.0 passed the whole suite. | `SoftBodyWorld.step` → `CollisionSolver.resolve_shell_contacts` |
| `shell_gate_factor` | 0.75 | 0.3–1 | none | Candidates for edge-skin contact are particles closer than this fraction of `ra + rb` to a particle of another jelly. Must stay above about 0.71 so every edge crossing yields a candidate. | `SoftBodyWorld.step` → `CollisionSolver.solve_body_pair` |
| `backend` | `GDSCRIPT` (the Jelly Lab scene sets `AUTO`) | `GDSCRIPT`, `RUST`, `AUTO` | none | Which solver runs the tick. Overridden by `-- physics=gdscript\|rust\|auto` or the project setting `jellypop/physics/backend`. See the architecture document, "Solver backends". | `SoftBodyWorld.current_backend` |
| `paused` | false | n/a | "Pause" button, Esc | Stops `_physics_process` stepping. | `SoftBodyWorld._physics_process`; toggled by `JellyLab.toggle_pause` |

The physics tick rate (60 Hz) is a Godot project setting (`project.godot`, default `physics/common/physics_ticks_per_second`), not a script value. Godot re-saved `project.godot` and dropped the explicit default (SESSION-001 §4).

## 3. Hard-coded constants (no UI, not exported)

Change these by editing the source.

| Constant | Value | Where | Effect |
|---|---|---|---|
| `AIR_DRAG_PER_SECOND` | 0.05 | `verlet_integrator.gd` | Small global drag on every particle. |
| `REST_SPEED` | 0.15 | `collision_solver.gd` | Impacts slower than this (px per substep) do not bounce, which prevents jitter at rest. |
| Per-substep move clamp | one `particle_radius` | `SoftBodyWorld.step` passes `body.particle_radius` as `max_step` | Anti-tunnelling and explosion guard. |
| Particle radius | derived | `SoftBody2D.build()` | Chosen so neighbouring particle circles just touch. It sets both the jelly-vs-jelly collision distance (`solve_body_pair`) and the wall margin. |
| Constraint rest lengths | derived | `SoftBody2D.build()` | Edge and bend rest lengths are taken from the initial circle. |
| `SHELL_EDGE_WINDOW` | 3 | `collision_solver.gd` | Edges on each side of the triggering particle searched for the nearest edge point in `resolve_shell_contacts` (the inside test still uses all edges). |
| `ShellBuffer` capacity | 256 | `collision_solver.gd` | Maximum edge-skin candidates per contact pass; extra candidates are dropped for that pass. |

## 4. Pointer drag: `GrabConstraint`

`scripts/physics/grab_constraint.gd`, owned by the world (`world.grab`).

| Parameter | Default | Notes |
|---|---|---|
| `max_step_factor` | 1.0 | Cap on the grab's own net displacement per particle per substep, in particle radii (`cap = particle_radius × factor`, about 7.3 px at the defaults). ≤ 0 disables the limiter. Enforced in `GrabConstraint.solve`; the budget is reset by `GrabConstraint.begin_substep()`, which `SoftBodyWorld.step` calls once per substep. Writes `positions` only, never `prev_positions`. No UI. Measured effect (SESSION-002 §13): pointer-jump time 42 to 9 ticks; no reduction in jelly tangling. |
| `strength` | 0.35 | Per-substep pull strength in [0, 1] for a jelly of mass 1. Effective strength is `clamp(strength / sqrt(mass), 0.02, 0.95)`, then iteration-corrected. **No UI and nothing outside the class sets it**; edit the default or assign `world.grab.strength`. |
| Grab spread | `max(1, n / 10)` particles each side | Hard-coded in `GrabConstraint.begin`: the nearest particle and its neighbours are pulled. |
| Pick margin | 16 px | Default argument of `SoftBodyWorld.pick_body(point, margin)`. |

Input handling (mouse down, motion, release) is in `JellyLab._unhandled_input` (`scripts/gameplay/jelly_lab.gd`). It only calls `world.pick_body`, `world.grab.begin`, sets `world.grab.target` and calls `world.grab.release`.

## 5. Lab and gameplay parameters

`scripts/gameplay/jelly_lab.gd`:

| Name | Value | Effect |
|---|---|---|
| `max_jellies` (export) | 16 | Cap for `spawn_jelly` (Space key and Spawn button). |
| `START_POSITION` | (240, 240) | Where the first jelly spawns on `reset_lab`. |
| `PALETTE` | colour array | Colours assigned to spawned jellies (`JellyController.setup` → `renderer.base_color`). |
| `SPAWN_CANDIDATES` | 24 | Candidate positions tried per `spawn_random()` call. |
| `SPAWN_ROW_TRIES` | 3 | Candidates per height; each further row is one `params.radius` higher (start y = 150). Horizontal margin `params.radius + 4`. |
| Spawn validity | `is_spawn_position_valid(at)` | Rejects a candidate inside an existing outline or closer than `params.radius + body.particle_radius` to it. `spawn_random()` returns `null` (spawns nothing) when no candidate is valid or `max_jellies` is reached; there is no fallback to an overlapping position. |
| Spawn counters | `spawn_attempted`, `spawn_accepted`, `spawn_refused_full`, `spawn_refused_no_space`, `spawn_candidates_rejected` | Reset by `reset_lab()`. Used by `tests/run_collision_tests.gd` (group 8). |

Keys (`_unhandled_input`): **R** reset, **Space** spawn, **D** debug overlay, **Esc** pause, **Tab** panel toggle. The key bindings are in code, not the Input Map. Tab calls `panel.toggle_expanded()` [V: `jelly_lab.gd` lines 119-134].

## 6. Rendering parameters: `JellyRenderer`

`scripts/rendering/jelly_renderer.gd`. These are **Inspector exports on the jelly scene only** (`scenes/jelly/jelly.tscn`); they are **not** in the in-game panel. The renderer reads physics state and never writes it.

| Parameter | Default | Range | Effect |
|---|---|---|---|
| `base_color` | `#ff5fa2` | n/a | Base hue. Overwritten per jelly by `JellyController.setup`. |
| `highlight_intensity` | 0.75 | 0–1 | Gloss and rim highlights. |
| `opacity` | 0.86 | 0.1–1 | Fill alpha (outline uses `opacity + 0.1`). |
| `outline_thickness` | 3.0 | 0–10 | Outline width. 0 disables it. |
| `eye_size` | 0.11 | 0–0.3 | Eye radius as a fraction of rest radius. |
| `show_face` | true | n/a | Face on or off. |
| `samples_per_segment` | 5 | 2–12 | Catmull-Rom samples between particles. Visual smoothness only. |

Other rendering values are constants: arena colours and `grid_spacing` / `view_size` (480×854, hard-coded) in `scripts/rendering/arena_renderer.gd`, and debug colours in `scripts/rendering/physics_debug_draw.gd`.

## 7. Where the controlling UI lives

`scripts/ui/debug_panel.gd` (`DebugPanel`) builds the sliders from a table in `_build_ui`. **To add a slider, add one `_add_row(...)` line.**
`_add_row(grid, title, target_object, property_name, min, max, step, on_change)`:
- `target` is `lab.params` or `lab.world`, so the panel can drive either.
- `on_change` is `""`, `"rebuild"` (→ `lab.rebuild_all()`) or `"mass"` (→ `lab.refresh_masses()`).
- Int properties are rounded automatically.

**Defaults** (`restore_defaults`) copies `_defaults_params` (a fresh `SoftBodyParams.new()`, i.e. the script defaults) into the shared params, resets `gravity`, `iterations` and `substeps` from the values captured in `setup`, then refreshes masses and rebuilds every jelly. It resets only what is in `copy_from` and `_default_world`, so a new world parameter must also be added to `_default_world`.

## 8. Quick lookup: "I want to change X, where do I go?"

| Goal | Change |
|---|---|
| Softer or firmer jelly | `SoftBodyParams.stiffness` (shape matching); see `shape_match_constraint.gd` |
| Stretchier or stiffer outline | `edge_stiffness` |
| Puffier or flatter jelly | `pressure` and `area_stiffness` |
| Bouncier | `elasticity` (walls); `damping` (internal wobble decay) |
| Heavier-feeling pointer drag | `mass`, or `GrabConstraint.strength` |
| Different gravity | `SoftBodyWorld.gravity` |
| Bigger or smaller jelly | `SoftBodyParams.radius`, then `rebuild_all()` |
| Different arena size | `SoftBodyWorld.bounds` **and** `ArenaRenderer.view_size` (kept separately, see BASELINE-STATUS §9) |
| Stability or performance | `substeps` and `iterations`; measure with `tests/profile_physics.gd` (`-- counts=10,16 recovery=0 rpasses=2` options) |
| Jellies pass into each other | `recovery_cap_factor`, `recovery_passes`, `contact_passes`, `shell_target_factor` on `SoftBodyWorld`; `GrabConstraint.max_step_factor` |
| Spawned jelly overlaps another | `JellyLab.is_spawn_position_valid`, `SPAWN_CANDIDATES` |
| Constraint maths | `scripts/physics/*_constraint.gd`; overview in `soft-body-architecture.md` |

**Both solvers:** the parameters in sections 1 to 4 mean the same on the Rust backend. The source locations given are those of the GDScript reference; the Rust equivalents are in `rust/jelly_physics/src/`. The floor height in section 2 was corrected from 774 to 778 on 2026-11-30.

## Known gaps in this reference
- **Not verified:** I did not read `distance_constraint.gd`, `area_constraint.gd` or `jelly_lab.gd`'s `_unhandled_input` bodies in full. Their parameter wiring above comes from `constraint_solver.gd`, `soft_body_2d.gd` and grep results.
- **No tests re-run.** Default values are the source defaults, not measurements.
- **Arena bounds and the view size are duplicated** rather than shared.
