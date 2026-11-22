# Soft-Body Architecture (Jelly Lab)

Describes the code as of SESSION-001 (2026-11-22). Update this document when the structure or algorithms change.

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
   - `CollisionSolver.solve_body_pair(a, b)` for every pair.
   - `project_bounds` again.

After the substeps, each body is checked with `is_state_finite()` (and rebuilt by `_recover()` if it fails), then `update_derived()` runs. Step cost is recorded in `last_step_usec` and `average_step_usec`.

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
| Jelly vs jelly | `collision_solver.gd` | AABB cull, then particle-vs-particle circles, inverse-mass weighted, once per substep |
| Drag | `grab_constraint.gd` | Nearest particle ± `N/10` neighbours with linear falloff weights, pulled toward `target + offset`. Strength `0.35/√mass`. Fling velocity comes free from Verlet |

**XPBD migration path:** replace `iteration_stiffness` with per-constraint compliance `α/h²`, and add accumulated λ arrays inside `DistanceConstraint` and `AreaConstraint`. The data model, world loop, renderer and gameplay stay unchanged.

## Rendering: `JellyRenderer._draw()`

The work buffers are reallocated only when the particle count changes. Each frame:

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

- Per-jelly gameplay state goes in `JellyController`.
- Size tiers map to `SoftBodyParams.radius` plus `SoftBody2D.build()`.
- Merge animation can use `pressure` (deflate or inflate) and `stiffness`.
- Merge triggers can use `CollisionSolver.solve_body_pair`'s return value (the contact count).
- Per-tier materials will need one `SoftBodyParams` per tier. All jellies currently share one instance.
