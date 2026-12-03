# Soft-Body Architecture (Jelly Lab)

Describes the code as of SESSION-001 (2026-11-22), with the collision sections from SESSION-003 and rendering invalidation from SESSION-005. Update this document when the structure or algorithms change.

## Layers

```
            JellyLab (scene controller: input, spawn/reset, HUD)
               │ owns                       │ configures
               ▼                            ▼
SoftBodyWorld (Node) ── steps ──► [SoftBody2D ...] ◄── reads ── JellyRenderer / PhysicsDebugDraw
   │ uses                              ▲ shared params
   ├─ VerletIntegrator                 └─ SoftBodyParams (Resource)
   ├─ ConstraintSolver ─► DistanceConstraint, AreaConstraint, ShapeMatchConstraint
   ├─ CollisionSolver (+ ContactBuffer)
   └─ GrabConstraint (pointer)
JellyController (one per jelly scene) creates its SoftBody2D, registers it with the world,
and binds the renderer.
```

- **Physics** (`scripts/physics/`): `RefCounted` data and static solvers. `SoftBodyWorld` is the only Node. It contains no drawing code.
- **Rendering** (`scripts/rendering/`): reads `SoftBody2D` state and never writes it. The renderers are Node2Ds with identity transforms that draw in world space.
- **Gameplay** (`scripts/gameplay/`): orchestration and the future home of game rules (tiers, merging).
- **UI** (`scripts/ui/debug_panel.gd`): edits `SoftBodyParams` and `SoftBodyWorld` properties live.

## Solver backends

`SoftBodyWorld` keeps the state and delegates each tick to a `PhysicsBackend` (`scripts/physics/backends/`):

| Backend | Class | Runs |
|---|---|---|
| `gdscript` | `GDScriptPhysicsBackend` | the reference solver: the schedule described under "Step" below, using the solver classes in `scripts/physics/` |
| `rust` | `RustPhysicsBackend` → GDExtension class `JellyPhysicsWorld` → crate `jelly_physics` (`rust/`) | the same schedule in native code |

- **State ownership:** `SoftBody2D`, `SoftBodyParams`, `GrabConstraint` and the contact buffer are the state that gameplay, rendering, UI and tests see, whichever backend runs. The Rust backend copies settings, parameters, particle state and the grab to the native world before each step and copies positions, previous positions, derived state and contacts back. Rest structure is copied only when `SoftBody2D.build_revision` changes. A world can switch backend between any two ticks.
- **Selection** (highest first): `use_backend()`, command-line user argument `-- physics=gdscript|rust|auto`, project setting `jellypop/physics/backend`, the `backend` property. The property defaults to GDScript; `jelly_lab.tscn` sets AUTO. RUST and AUTO fall back to GDScript with a warning when the library is not loaded. The HUD shows the active backend.
- **Array identity:** the Rust backend replaces `positions` and `prev_positions` each tick, so references to them must not be kept across ticks.
- **Keeping the two alike:** any solver change must be made in both, then checked with `tests/parity/run_parity.ps1` and `tests/run_backend_tests.gd` (see `RUST-PHYSICS-PARITY.md`).

## Scene tree

`scenes/main/jelly_lab.tscn`:
```
JellyLab (Node2D, jelly_lab.gd)
├─ Camera2D            position (240, 427), zoom 1
├─ World (Node)        soft_body_world.gd
├─ Arena (Node2D)      arena_renderer.gd
├─ Jellies (Node2D)    container for instanced jelly.tscn
├─ DebugDraw (Node2D)  physics_debug_draw.gd, hidden by default
└─ UI (CanvasLayer)
   ├─ DebugPanel (PanelContainer, debug_panel.gd, built in code)
   └─ Hud (Label)
```
`scenes/jelly/jelly.tscn`: `Jelly (Node2D, jelly_controller.gd)` with child `Renderer (Node2D, jelly_renderer.gd)`.

## Data model: `SoftBody2D`

- Particle state is stored as packed arrays: `positions`, `prev_positions`, `inv_masses`. All particles share one `particle_radius`.
- `build(center)` places N particles on a ring. It sets `ring_radius = radius / (1 + π/N)` and `particle_radius = ring_radius·π/N`, so neighbouring particle circles touch and ring + r equals `params.radius`.
- Rest data: `rest_offsets` (relative to the centroid), signed `rest_area`, and `winding_sign`, used for outward normals.
- Derived each tick by `update_derived()`: `centroid`, `rotation` (least-squares fit to the rest shape) and `aabb` (including the particle radius).
- `build_static_outline(outline, particle_radius)` (SESSION-017) builds an immovable body instead: a particle ring along a polygon with every inverse mass 0 (`is_static`). The JellyPop platforms use it; see `JELLYPOP-MVP.md`.
- **Packed-array aliasing:** solvers write through locals (`var pos := body.positions`). In Godot 4.7.2 these share storage with the body. This was verified empirically in SESSION-001; it's a GDScript semantic the hot loops rely on.

## Step: `SoftBodyWorld.step(dt)`

`_physics_process` runs at 60 Hz (the project default) and calls `step(dt)` unless `paused` is set. The step runs `substeps` sub-steps (default 4), each with `h = dt / substeps`:

1. For each body:
   - `VerletIntegrator.integrate(body, g, h, max_step = particle_radius)`.
   - `CollisionSolver.resolve_bounds_with_response(...)`.
   - `ConstraintSolver.solve_substep(body)`: bending and shape matching.
2. Repeat `iterations` times (default 6):
   - `ConstraintSolver.solve_iteration(body, iterations)` for each body: edges and area.
   - `grab.solve(iterations)`.
   - `CollisionSolver.project_bounds(body, bounds)` for each body.
3. If there are at least 2 bodies:
   - `update_bounds()` on each body.
   - `contact_passes` times (default 1): `CollisionSolver.solve_body_pair(a, b)` for every pair (it also lists deep particle contacts for the edge-skin step), then `CollisionSolver.resolve_shell_contacts` on that list, then up to `recovery_passes` (default 2) rounds of `CollisionSolver.recover_embedded(a, b)` and `recover_embedded(b, a)` for every pair. A further recovery round runs only while the previous round recovered a particle; with nothing embedded a repeat cannot find anything, so this is exact.
   - `project_bounds` again.

After the substeps, each body is checked with `is_state_finite()` (and rebuilt by `_recover()` if it fails), then `update_derived()` runs. Step cost is recorded in `last_step_usec` and `average_step_usec`. Finally the world emits `stepped(dt)`; listeners (the JellyPop game) may add or remove bodies there, because the solver is not running.

## Algorithms

| Component | File | Method |
|---|---|---|
| Integration | `verlet_integrator.gd` | Position Verlet `x' = x + (x − x_prev) + g·h²`. Internal damping `v = v̄ + (v − v̄)(1 − damping·h)` (doesn't slow free fall) plus air drag of 0.05/s. Displacement clamped to `max_step` |
| Edges | `distance_constraint.gd` | PBD distance constraint on (i, i+1), inverse-mass weighted |
| Bending | `distance_constraint.gd` | The same solver on (i, i+2) "skip" pairs, run once per substep |
| Area | `area_constraint.gd` | `C = A − A_rest·pressure`, shoelace area, `∇ᵢA = ½(y₊ − y₋, x₋ − x₊)`, global PBD projection. Gradients are computed into a reusable scratch buffer first |
| Firmness | `shape_match_constraint.gd` | Rotation-only shape matching: `goal = c + R(θ)q`, with `θ = atan2(Σ q×p, Σ q·p)`. No net force or torque |
| Stiffness conversion | `constraint_solver.gd` | `iteration_stiffness(k, n) = 1 − (1 − k)^(1/n)`, so the material is roughly independent of the iteration count |
| Boundaries | `collision_solver.gd` | Half-spaces: floor (`bounds.end.y`), left and right walls, open top. After integration, each contact's implicit velocity is reflected by `elasticity` and its tangential part scaled by `1 − friction`. Normal speeds below `REST_SPEED` (0.15 px/step) don't bounce |
| Jelly vs jelly | `collision_solver.gd` | AABB cull, then particle-vs-particle circles, inverse-mass weighted, once per substep (`solve_body_pair`) |
| Edge-skin contact | `collision_solver.gd` | `resolve_shell_contacts`: particles that are outside another outline but nearer to one of its edges than `shell_target_factor × (ra + rb)` are pushed away from the nearest edge point. Candidates are only particles found far inside the contact distance in `solve_body_pair`, so ordinary resting contacts are never scanned. Catches an edge cutting through another outline's corner with no particle inside. See below |
| Penetration recovery | `collision_solver.gd` | `recover_embedded(a, b)`: particles of `a` inside the outline of `b` are moved out through the nearest boundary point, with a momentum-conserving, mass-weighted correction capped at `recovery_cap_factor` particle radii per call. See "Penetration recovery" below |
| Drag | `grab_constraint.gd` | Nearest particle ± `N/10` neighbours with linear falloff weights, pulled toward `target + offset`. Strength `0.35/√mass`. The grab's own displacement per particle per substep is capped at `particle_radius × max_step_factor` (default 1.0; `begin_substep()` resets the budget; only `positions` is written, so no velocity is created). Fling velocity comes free from Verlet |

**XPBD migration path:** replace `iteration_stiffness` with per-constraint compliance `α/h²`, and add accumulated λ arrays inside `DistanceConstraint` and `AreaConstraint`. The data model, world loop, renderer and gameplay stay unchanged.

## Penetration recovery (`CollisionSolver.recover_embedded`)

**Why.** `solve_body_pair` reacts only when two particle *circles* overlap. A particle that has slipped between two particles of the other ring, or been pushed past it, is never separated again, so a tangle persists forever (SESSION-002, SESSION-003). Recovery tests whether a particle is *inside the outline* of another body and moves it back out.

**Detection.** For each ordered pair, particles of `a` inside `b`'s shrunk bounding box are tested with `Geometry2D.is_point_in_polygon` (native, cheap) as a pre-filter. A positive is then **confirmed with an even-odd ray-crossing count** that is computed inside the same all-edges loop used for the closest-point search. The confirmation matters: the native test triangulates the outline, and for a non-simple (momentarily self-crossing) outline it can report a point far outside as inside. Moving such a point "toward the nearest edge" would pull an innocent particle into the jelly. SESSION-003 measured 20 such false positives in one run of the suite and none in the opposite direction. Particles with non-finite positions and outlines with fewer than 3 particles are skipped.

**Closest point.** Every edge `k` (from `e0 = b[k]` to `e1 = b[k+1]`) is tested, so concave outlines need no special case. `t = clamp((p - e0)·(e1 - e0) / |e1 - e0|², 0, 1)`, `q = e0 + t(e1 - e0)`. A zero-length edge (`|e1 - e0|² < 1e-12`) collapses to its vertex (`t = 0`). The outward direction is `n = (q - p) / |q - p|`: for a point inside the polygon the nearest boundary point lies outward, and this is well defined at vertices (`t = 0` or `1`), where one edge normal is not. If `p` is exactly on the boundary, the edge normal `winding_sign · (T.y, -T.x)` is used; if that edge is also degenerate the particle is left for a later substep.

**Positional correction.** Inverse masses `wa` (particle), `w0`, `w1` (edge ends); edge effective inverse mass `we = (1-t)² w0 + t² w1`. Movement `Δ = min(|q - p| + (ra + rb), cap)` with `cap = particle_radius · recovery_cap_factor`, where `ra + rb` is the clearance `solve_body_pair` uses for ordinary contacts. `Λ = Δ / (wa + we)` and
`d_p = +Λ wa n`, `d_e0 = -Λ w0 (1-t) n`, `d_e1 = -Λ w1 t n`.
The particle and the point `(1-t)e0 + t e1` separate by `Λ(wa + we) = Δ`, and `wa⁻¹ d_p + w0⁻¹ d_e0 + w1⁻¹ d_e1 = 0` (momentum is conserved). Running the routine for `(a, b)` and `(b, a)` handles both bodies; the heavier body moves less.

**Verlet state: the sign derivation.** Velocity is implicit: `v = pos - prev`.
1. *Pure translation.* Adding the same `d` to `pos` and to `prev` gives `v' = (pos + d) - (prev + d) = v`. So for an embedded particle every positional correction is applied as `pos += d; prev += d` and the separation injects **no** velocity. (`solve_body_pair`'s ordinary contacts keep moving `pos` only, as before; their corrections are small.)
2. *Changing a velocity with `pos` fixed.* To make the new velocity `v + Δv`, `pos - prev' = v + Δv`, hence `prev' = pos - v - Δv = prev - Δv`. **`prev` moves opposite to the desired velocity change.**
3. *Removing inward relative velocity.* After step 1 let `v_e = (1-t) v_e0 + t v_e1` and `vrel = (v_p - v_e)·n`. `vrel < 0` means the particle is moving into `b`. Needed change `-vrel`, distributed with the same weights: `s = -vrel / (wa + we)`, giving `Δv_p = +s wa n`, `Δv_e0 = -s w0 (1-t) n`, `Δv_e1 = -s w1 t n`. By rule 2: `prev_p -= s wa n`, `prev_e0 += s w0 (1-t) n`, `prev_e1 += s w1 t n`. Check: `vrel` changes by `s(wa + we) = -vrel`, so it becomes 0. Only the approaching normal component is removed; tangential and separating motion are untouched.
4. *Grab motion.* The grab changes `pos` only (and is capped per substep), so by the time the contact pass runs it is part of `pos - prev` and is treated as ordinary approach velocity along `n`. Nothing special applies to it; pointer motion along or away from the contact is unaffected.

`tests/run_collision_tests.gd` group 9 asserts these properties directly (momentum sum 0, tangential and separating velocity unchanged, approach velocity zeroed, vertex/midpoint/centre/degenerate/NaN/self-crossing cases).

**Scheduling.** Defaults (`recovery_cap_factor = 1.0`, `recovery_passes = 2`, `contact_passes = 1`) come from the measured experiment in SESSION-003 §8; the more expensive schedule `contact_passes = 2` was rejected for its cost.

## Edge-skin contact (`CollisionSolver.resolve_shell_contacts`)

**Why.** Recovery sees only particles *inside* an outline. SESSION-003 found a stuck state in which two outlines cross each other (an edge of one cuts through a corner of the other) while no particle is inside either: the pile never settled (mean speed 0.26 px/substep after 10 s) and edges crossed permanently.

**How.** `solve_body_pair` already measures the distance of every particle pair. A particle closer than `shell_gate_factor × (ra + rb)` (default 0.75, about 11 px, while resting contacts stay near 14.7 px) is recorded in a preallocated `ShellBuffer` together with the nearby particle of the other body. If an edge of length L crosses another outline's edge, its closer end particle lies within L/2 of that edge, so such a crossing always produces a candidate. For each candidate: the exact even-odd crossing count over all edges decides "inside" (those belong to recovery and are skipped); otherwise the nearest edge point `q` is searched in a window of `SHELL_EDGE_WINDOW` (3) edges around the triggering particle (an optimization: scanning all edges cost about +14% on the dragging workload), `n = (p - q) / |p - q|`, and if `|p - q| < shell_target_factor × (ra + rb)` the particle is pushed along `n` and the edge ends the opposite way, with the same mass-weighted, momentum-conserving split as recovery and a per-call cap of `recovery_cap_factor` particle radii. The correction is position-only like ordinary contacts (the particle is not embedded, so the translate-pos-and-prev rule of recovery does not apply).

**Measured (SESSION-003 §9):** `shell_target_factor` 0.6 left 3 stuck crossings in the full suite, 0.85 passed every geometry check but one speed check peaked at 22.9 px against its 21.9 px limit, 1.0 passed everything; it removed the stuck crossing case and cut peak drag penetration from a mean of 1.3 px to 0.0 px.

**Known limits.** Candidates need a particle pair within the gate distance; a crossing between very stretched edges (longer than about 2.4 × the rest length) may not produce one. The nearest-edge window assumes the outline is not folded back on itself near the triggering particle. Neither was observed; both are untested.

## Spawn validation (gameplay layer)

`JellyLab.spawn_random()` (used by Space and the Spawn button) picks up to 24 candidate positions (random x, rows `SPAWN_ROW_TRIES` = 3 candidates per height, each row one `params.radius` higher) and accepts the first that passes `JellyLab.is_spawn_position_valid(at)`. A candidate is rejected if its centre is inside an existing jelly's outline, or closer to that outline than `params.radius + body.particle_radius` (new jelly's outer radius plus the existing jelly's particle radius). If no candidate passes, or `max_jellies` is reached, nothing is spawned and `null` is returned; it never falls back to an overlapping spot. Counters `spawn_attempted`, `spawn_accepted`, `spawn_refused_full`, `spawn_refused_no_space` and `spawn_candidates_rejected` are reset by `reset_lab()`. `spawn_jelly(at)` itself does not validate (explicit positions are the caller's business). The physics code is not involved.

## Rendering: `JellyRenderer`

### Redraw invalidation (SESSION-005)

Godot keeps a canvas item's last draw commands, so `JellyRenderer` requests a redraw only when something `_draw()` reads has changed since `_draw()` last ran. With `invalidation_enabled = false` it requests one every frame (the earlier behaviour).

| Input | How a change is detected |
|---|---|
| Particle positions, centroid, AABB corners | Moved more than `REDRAW_EPSILON` (0.05 px) from the drawn state |
| Rotation | Changed by more than 2 × epsilon / radius |
| Particle count, particle radius, winding sign, `params.radius`, blink value | Any change |
| `body`, `base_color`, `highlight_intensity`, `opacity`, `outline_thickness`, `eye_size`, `show_face`, `samples_per_segment`, `invalidation_enabled` | Setter calls `invalidate()` |
| Application resumed or focused | `invalidate()` |

- The comparison is against the **drawn** state, so slow drift accumulates and the picture is never staler than the epsilon.
- `queue_redraw()` is only a request: a hidden node or one outside the tree does not run `_draw()`, and Godot redraws it itself when shown or re-added. The drawn state and the dirty flag are therefore updated only inside `_draw()`.
- A new input to `_draw()` (selection, merge effects) must be compared in `_needs_redraw()` or call `invalidate()`.
- `draw_count` and `skip_count` expose the behaviour to tests (`tests/run_render_invalidation_tests.gd`; pixels: `tests/run_render_pixel_tests.gd`).
- Settled piles of 8 or more jellies keep a sub-pixel jitter (about 0.03 px per tick), so some of them still redraw periodically (SESSION-005).

### `_draw()`

The work buffers are reallocated only when the particle count changes. Each redraw:

1. **Hull:** each particle is offset outward by `particle_radius` along its normal, `(t.y, −t.x)·winding_sign`.
2. **Outline:** a closed uniform Catmull-Rom spline with `samples_per_segment` samples per segment (5).
3. **Fill:** `RenderingServer.canvas_item_add_triangle_array` builds a fan from the centroid. The core vertex is lightened, and rim vertices are lighter on top and darker below. A fan can't fail to triangulate, even when the outline self-intersects.
4. **Finish:** an inset glass rim, a darkened outline, fixed upper-left highlights (they don't rotate with the body), and a face. The eyes, cheeks and mouth follow `body.rotation` and squash with the AABB, and the eyes blink randomly.

`PhysicsDebugDraw` draws:
- bending (blue) and edge (green) constraints
- particle circles and indices
- AABBs, centroid and rotation axis
- `world.contacts` (red), recorded on the last substep only
- the grab target

## Input: `JellyLab._unhandled_input`

- **Keys** (physical keycode): R `reset_lab`, Space `spawn_random`, D `toggle_debug`, Esc `toggle_pause`, Tab `panel.toggle_expanded`.
- **Left mouse:**
  - Press: `world.pick_body` (AABB + 16 px margin, nearest centroid), then `grab.begin`.
  - Release: `grab.release`.
  - Motion: updates `grab.target`.
- **Coordinates:** event positions are converted with `get_viewport().get_canvas_transform().affine_inverse()`.
- **Touch:** works through Godot's default mouse-from-touch emulation.
- **Panel controls** use `FOCUS_NONE`, so Space and Tab never activate buttons.

## Extension points for the merge game

*Superseded by the JellyPop MVP (SESSION-017, `JELLYPOP-MVP.md`): tiers have one `SoftBodyParams` each in `JellyTiers`, gameplay state is in `JellyController`, merges replace two bodies with a new one between steps (`SoftBodyWorld.stepped`), and contact is tested by particle distance in `MergeRules`. The notes below are kept as written.*

- Per-jelly gameplay state goes in `JellyController`.
- Size tiers map to `SoftBodyParams.radius` plus `SoftBody2D.build()`.
- Merge animation can use `pressure` (deflate or inflate) and `stiffness`.
- Merge triggers can use `CollisionSolver.solve_body_pair`'s return value (the contact count).
- Per-tier materials will need one `SoftBodyParams` per tier. All jellies currently share one instance.
