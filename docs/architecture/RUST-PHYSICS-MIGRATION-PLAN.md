# Rust physics migration plan

**Written:** Checkpoint 0 (SESSION-006), 2026-11-30. **Branch:** `feature/rust-physics-engine`, created from `6aba44a` with the uncommitted SESSION-004/005 work left in the working tree and **not** part of this migration's commits.

Evidence labels: **[V]** verified against current source or by a command in this migration · **[M]** measured · **[R]** reported earlier · **[A]** assumption · **[U]** unknown.

## 1. Goal and rules

Move the soft-body solver from GDScript to Rust, integrate it through GDExtension, keep the GDScript solver as reference and fallback, and measure the result on desktop and Android.

Port first, optimise second: no change to algorithms, ordering, parameters, timestep, substeps, iterations or particle counts. Sleeping, broad-phase changes, threading, SIMD and layout tuning are later work.

## 2. Existing architecture [V]

```
JellyLab (input, spawn, HUD) ─┬─> SoftBodyWorld (Node) ── step() ──> [SoftBody2D ...]
JellyController (per jelly) ──┘      VerletIntegrator, ConstraintSolver, CollisionSolver, GrabConstraint
JellyRenderer / PhysicsDebugDraw ── read SoftBody2D, contacts, grab
DebugPanel ── writes SoftBodyParams and world properties
```

### 2.1 Execution flow, one 60 Hz tick (`soft_body_world.gd`)

```
SoftBodyWorld._physics_process(delta)         returns when paused
 step(dt); h = dt / max(substeps,1); contacts.clear()
 repeat substeps:                             contacts recorded on the last substep only
   for body (array order):
     VerletIntegrator.integrate               mean-velocity pass, damping, gravity, clamp to one particle radius
     CollisionSolver.resolve_bounds_with_response
     ConstraintSolver.solve_substep           bending (i,i+2), then shape matching
   grab.begin_substep()
   repeat iterations:
     for body: edges (i,i+1), then area       stiffness = 1-(1-k)^(1/iterations)
     grab.solve(iterations)
     for body: project_bounds
   if bodies > 1:
     for body: update_bounds                  AABBs not refreshed again in this substep
     repeat contact_passes:
       shell.clear(); every pair a<b: solve_body_pair (lists edge-skin candidates, max 256)
       resolve_shell_contacts
       up to recovery_passes rounds: every pair a<b: recover_embedded(a,b), recover_embedded(b,a);
                                     stop after a round that recovered nothing
     for body: project_bounds
 for body: non-finite -> _recover (rebuild at top centre, release grab, signal); update_derived
 timing
```

Then each frame `JellyRenderer._process` compares body state with what it last drew and redraws if needed.

### 2.2 Current API and who depends on it [V]

| Consumer | Reads | Writes / calls |
|---|---|---|
| `JellyLab` | `world.bodies`, `bounds`, `paused`, `average_step_usec`, `grab.is_active()` | `pick_body`, `grab.begin/target/release`, `paused`; spawn check reads positions, AABB, radius |
| `JellyController` | `grab.body`, `centroid` | `add_body`, `remove_body`, `SoftBody2D.new`, `build` |
| `JellyRenderer` | positions, centroid, AABB, rotation, particle count and radius, winding, `params.radius` | nothing |
| `PhysicsDebugDraw` | the above, constraint index arrays, `contacts`, `grab` | nothing |
| `DebugPanel` | world and params properties | `params.*`, `gravity`, `iterations`, `substeps`; via `JellyLab`: `update_mass`, `build` |
| Tests | everything | step the world manually, set positions, call `build`, call `CollisionSolver.recover_embedded` directly |

**Consequence for the design:** tests and gameplay write `SoftBody2D` state directly. `SoftBody2D` therefore stays the shared state that everyone sees, and a backend is only a way of advancing it by one tick.

## 3. Proposed design

```
SoftBodyWorld (facade, unchanged API) ── backend
   ├─ GDScriptBackend   the existing schedule, moved verbatim
   └─ RustBackend       upload state -> JellyPhysicsWorld.step() -> download state
                              │ GDExtension (thin adapter)
                        jelly_physics (pure Rust core, no dependencies)
```

- **Backend interface:** `PhysicsBackend.step(world, dt)` and `backend_name()`. Selection: command-line user argument `physics=gdscript|rust|auto`, else project setting `jellypop/physics/backend`, else the world's `backend` export. The export defaults to GDScript, so tools that build a bare `SoftBodyWorld` keep measuring the reference. The Jelly Lab scene selects `auto` (Rust when the library loads, otherwise GDScript with a warning).
- **State ownership:** `SoftBody2D` holds the state at tick boundaries. Each tick the Rust backend uploads positions, previous positions, inverse masses and parameters, steps, and writes positions, previous positions, centroid, rotation, AABB and contacts back. Structural data is uploaded only when `SoftBody2D` is rebuilt (a new revision counter). So external writes keep working and switching backend mid-run loses nothing. The price is copying the state each way, which will be measured.
- **Grab:** `GrabConstraint` stays the gameplay interface. It chooses the grabbed patch; the backend sends the patch and target to Rust.
- **Non-finite recovery:** Rust reports the affected bodies and `SoftBodyWorld._recover` handles them as today.

### 3.1 Workspace

```
rust/
  Cargo.toml, Cargo.lock, .gdignore
  jelly_physics/              core: math, params, body, integrator, constraints, boundary,
                              collision, grab, world
  jelly_physics_gdextension/  cdylib: class JellyPhysicsWorld
  jelly_physics_bench/        benchmark and parity-replay binaries
bin/jelly_physics.gdextension  committed; built libraries are copied beside it and ignored by git
```

### 3.2 Data layout

Per body: `Vec<Vec2>` for positions, previous positions, rest offsets and area gradients; `Vec<f32>` for inverse masses and rest lengths. Ring edges and bending pairs are implicit `(i, i+1)` and `(i, i+2)`, in the same order as today.

Array-of-structs is chosen over struct-of-arrays for the port: it matches `PackedVector2Array` (one copy per array across the boundary), and the whole state at 32 jellies is about 38 KB [R], which fits first-level cache. The sequential distance constraints gain little from splitting `x` and `y` [R]. This is revisited only with benchmark evidence.

### 3.3 Numerical semantics [V from Godot 4.7.2 source]

| Rule | Port |
|---|---|
| `Vector2` components and vector operations are 32-bit | `Vec2 {x: f32, y: f32}` with the same operation order |
| `Vector2 * float`: the scalar is narrowed to 32-bit first | same cast |
| GDScript scalar expressions, including component reads, are 64-bit | `f64` at the same points, narrowed where GDScript stores into a vector or packed float array |
| `minf`, `maxf`, `clampf`, `Vector2.min/max` are ternaries (NaN behaviour matters) | own helpers, not `f64::min/max/clamp` |
| `normalized()` returns zero for non-finite or zero-length input | same |
| `Rect2.has_point` / `intersects` / `grow` | same comparisons (`has_point` accepts NaN) |
| `Geometry2D.is_point_in_polygon`: crossing count against a far point, on-edge counts as inside | ported from `core/math/geometry_2d.h` |
| `sin`, `cos`, `atan2`, `pow` use the platform C library | Rust standard library; agreement is a thing to measure, not assume |
| No fused multiply-add | Rust does not contract by default; no `target-cpu` flags |

The profiling experiment found identical state hashes for GDScript physics on Windows x86-64 and Android ARM64 [R], so exact reproduction across both is plausible [A].

## 4. Dependencies

| Crate | Version | Used by | Note |
|---|---|---|---|
| none | | `jelly_physics`, bench | standard library only |
| `godot` (godot-rust) | `=0.5.6`, feature `api-4-7` | adapter only | latest on crates.io [V, `cargo info`]; MSRV 1.94, local rustc 1.95.0 [V]; MPL-2.0 |

`Cargo.lock` is committed. Approval for native code and this dependency comes from the owner's migration brief.

## 5. Platforms

| Target | Local toolchain [V] | Plan | Binding status [R, audit §9.3] |
|---|---|---|---|
| Windows x86-64 | MSVC target, VS 2022 | build and test | mainstream |
| Android ARM64 | JDK 17, SDK `E:\Android\Sdk` (API 35, build-tools 35.0.1), Godot templates; **no NDK, no `aarch64-linux-android` target, no cargo-ndk** | needs the owner's agreement to install | experimental; check 16 KB page alignment (NDK r28+) |
| iOS ARM64 | not possible on Windows | document only | experimental |
| Web | no Emscripten, stable toolchain only | investigate; GDScript backend is the fallback | experimental; needs nightly, Emscripten, special export settings |

## 6. Numerical parity strategy

Tolerances are fixed here, before any comparison has been run.

- **Goal:** bit-identical positions, previous positions, centroid, rotation, AABB and contact points on Windows x86-64, for every scenario.
- **Acceptance if bit identity is not reachable:**
  - single phase from identical input: largest difference ≤ 0.001 px and identical hit, recovery and contact counts;
  - full step: largest difference ≤ 0.01 px over the first 120 ticks; later divergence explained by a named cause; identical pass/fail in the behaviour and collision suites.
- Anything else fails, and Rust is not selected as the production backend.

Method: a GDScript script drives the reference solver and records inputs and expected outputs to binary trace files; a Rust binary replays the inputs and compares every tick without resynchronising, reporting the first differing tick and the largest difference. Single-phase cases cover each solver function, including the polygon test. Scenarios: 1, 2, 4, 8, 16, 24 and 32 jellies (settle, drag, release, settle), the collision-suite drag matrix, spawn and removal, parameter extremes, mixed sizes and masses, degenerate and non-finite input, and random fuzzing. After integration, the existing suites run on both backends and their outputs are compared.

## 7. Test architecture

| Layer | Where |
|---|---|
| Rust unit and behaviour tests | `rust/jelly_physics/tests/`, `cargo test --workspace` |
| Parity traces | `tests/parity/` (GDScript writer), `jelly_physics_bench` (replay) |
| Extension lifecycle | `tests/run_native_backend_tests.gd` |
| Existing behaviour and collision suites | unchanged, run with `-- physics=gdscript` and `-- physics=rust` |

## 8. Performance strategy

Benchmarks: a standalone Rust binary (4, 8, 16, 24, 32 jellies; settled, dragging, multiple collisions, chain reaction; mean, P95, worst, per-phase time, allocations, long soak) and a Godot script measuring both backends through the real world, including transfer cost. Desktop numbers never stand in for phone numbers.

Targets (provisional): 16 jellies ≤ 4 ms, 24 ≤ 4 ms, 32 ≤ 6 ms physics tick on the M52. Note: with today's renderer and a capped CPU, the profiling report allows only about 3.7 ms of physics for 16 moving jellies at 60 FPS [R], and 24 or 32 also need cheaper rendering [R].

## 9. Sequence

0 plan and baseline → 1 Rust core → 2 parity → 3 GDExtension → 4 backend abstraction and Jelly Lab → 5 desktop benchmarks → 6 Android → 7 production build and manual checks → 8 platforms and handover. One commit per successful checkpoint, pushed to the feature branch. Nothing is merged to `main`.

## 10. Risks

| Risk | Mitigation |
|---|---|
| C library differences change `sin`/`atan2`/`pow` results | measured by single-phase parity; tolerances above |
| Contacts are order dependent and chaotic | same body order and loop order; per-tick comparison |
| Hidden Rust fallback makes a "Rust" test run GDScript | tests assert the active backend name |
| Missing native library breaks a platform's export or startup | GDScript fallback; verify per platform |
| State copying eats the gain | measured separately from solver time |
| Two solvers drift apart over time | parity harness stays in the repository |
| Android toolchain, 16 KB pages, Web, iOS | tracked as blockers; desktop work continues |

## 11. Rollback

1. **Run time:** `-- physics=gdscript`, or set project setting `jellypop/physics/backend` to `gdscript`.
2. **Project:** set the `backend` property of `World` in `jelly_lab.tscn` to GDScript.
3. **Remove native code:** delete `bin/jelly_physics.gdextension` and the libraries; the world falls back to GDScript.
4. **Git:** stay on `main`; the migration lives only on the feature branch.

Each route is to be verified before the migration is called complete.

## 12. Baseline

Recorded in `docs/session-log/reports/SESSION-006.md`.
