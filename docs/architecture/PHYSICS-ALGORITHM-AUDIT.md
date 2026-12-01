# JellyPop Physics Algorithm Audit

**Date:** 2026-11-28. **Code audited:** working tree at `6aba44a` plus the uncommitted SESSION-004/005 changes (none of which touch `scripts/physics/`).
**Type:** inspect and report. No project code, parameter, test or existing document was changed. This file is the only addition.

## Evidence labels

| Label | Meaning |
|---|---|
| **[M]** | Measured in this audit (scratch copy outside the repository; section 7.4) |
| **[R]** | Measured and reported in an earlier session; not re-run |
| **[C]** | Derived from reading the current source |
| **[E]** | Estimate calculated from [M]/[R] numbers; not itself measured |
| **[H]** | Hypothesis or expectation, untested |
| **[U]** | Unknown |
| **[X]** | From external documentation (section 13) |

[M] and [R] correspond to the project's [V] and [R]; [E] and [H] to [A].

---

## 1. Executive summary

1. **The solver's cost is interpreter work repeated many times, not one bad algorithm.** At 16 jellies about 70% of the desktop tick is per-body work (edges, area, boundary projection, smoothing, integration) that runs up to 24 times per tick over every particle [M][C]. It is already linear.
2. **The contact system is the part that grows.** Pair pass plus penetration recovery go from 2.5 ms at 16 jellies to 7.8 ms at 32 on the desktop (doubling jellies, 3.2x the cost) [M]. At 32 jellies with one being dragged, penetration recovery is the largest single phase [M].
3. **Recovery's cost is not where it was thought to be.** The native point-in-polygon call runs only about 120 times per tick at 16 settled jellies, roughly 0.02 ms of about 1.2 ms. The cost is rejecting pairs and particles in GDScript [M]. Godot 4.7.2's function is a crossing count, not a triangulation [X], contrary to project documentation.
4. **Behaviour-preserving GDScript fixes exist but are small:** about 1 ms of 9.4 ms at 16 jellies and about 3 ms of 22.4 ms at 32 (desktop) [E]. Worth doing; not enough for any target.
5. **No spatial grid is justified.** With 640 particles the brute-force narrow phase does about 6,000 distance checks per substep. A grid would cut that to about 800 candidates but adds about 640 insertions and thousands of cell lookups per substep, and would change the contact order [M][E].
6. **32 jellies under 6 ms needs roughly a 7x faster physics tick on the reference phone** (estimated 41 ms today) [E]. Exact fixes and threading in GDScript cannot plausibly reach it. A native core is the credible route [H]; its speed on this workload has not been measured.
7. **Rendering blocks the 24 and 32 jelly targets regardless of physics.** Redrawing moving jellies costs about 0.5 ms each in script on the phone, so about 16 ms at 32 before any physics [E from R].
8. **All phone numbers come from debug builds** [R]. No release-build measurement exists [U]. Measuring it is the recommended next experiment.

---

## 2. Existing architecture and execution flow

### 2.1 Execution flow [C]

```
Input events -> JellyLab._unhandled_input
    pick_body / grab.begin / grab.target / grab.release / spawn_random / reset_lab

Godot physics callback, 60 Hz (project default), up to 8 catch-up steps per frame
SoftBodyWorld._physics_process(delta)            returns early if paused
 └─ step(dt)                                      h = dt / substeps (4)
     contacts.clear()
     repeat SUBSTEPS (4):
       1. for body:  VerletIntegrator.integrate        (mean velocity pass + integrate, clamp to 1 radius)
                     CollisionSolver.resolve_bounds_with_response   (rewrites prev: bounce, friction)
                     ConstraintSolver.solve_substep    bending (i, i+2), then shape matching
       2. grab.begin_substep()
          repeat ITERATIONS (6):
            for body: ConstraintSolver.solve_iteration  edges (i, i+1), then area
            grab.solve(iterations)                      one body, about 5 particles
            for body: CollisionSolver.project_bounds
       3. if bodies > 1:
            for body: update_bounds()                   AABBs are not refreshed again in this substep
            repeat contact_passes (1):
              shell.clear()
              for every unordered pair (a, b):  solve_body_pair      AABB cull, particle contacts,
                                                                     lists edge-skin candidates
              resolve_shell_contacts(candidates)                     edge-skin push-out
              repeat recovery_passes (<= 2; stop if nothing recovered):
                for every unordered pair: recover_embedded(a, b), recover_embedded(b, a)
            for body: project_bounds
     for body: is_state_finite() (else rebuild)  ->  update_derived()  (centroid, rotation, AABB)
     record last_step_usec

Frame (_process / _draw)
 JellyRenderer._process: _needs_redraw() compares positions, centroid, aabb, rotation, radius,
                         winding -> queue_redraw() -> _draw() reads the same state
 PhysicsDebugDraw (hidden by default) reads bodies, constraints, world.contacts, grab
 JellyLab._process: HUD text
```

Stiffness: edge and area stiffness are converted per iteration with `1 - (1 - k)^(1/iterations)`. Bending, shape matching, boundary friction, the integrator's one-radius step clamp and the recovery cap act **per substep** [C].

### 2.2 Subsystems [C]

| # | Subsystem | Source | Iterates over | Allocates per tick | Geometry work | Repeated work that could be avoided |
|---|---|---|---|---|---|---|
| 1 | Integration and damping | `verlet_integrator.gd` `integrate`; `SoftBody2D.mean_step_velocity` | particles, 2 passes | no | normalize only when clamped | mean-velocity pass is separate |
| 2 | Boundary response | `collision_solver.gd` `resolve_bounds_with_response` | particles | no | none | contact points recorded even with overlay hidden |
| 3 | Bending | `distance_constraint.gd` `solve` | 20 constraints | no | `length()` | index arrays for a fixed ring |
| 4 | Shape matching | `shape_match_constraint.gd`; `compute_centroid`, `compute_rotation` | particles, 3 passes | no | `atan2`, `cos`, `sin` | centroid and rotation passes could merge |
| 5 | Edges | `distance_constraint.gd` | 20 constraints, 24x/tick | no | `length()` | `pow` for stiffness on every call |
| 6 | Area | `area_constraint.gd` | particles, 2 passes, 24x/tick | no (scratch buffer reused) | shoelace and gradient | `%` per particle; `pow` per call |
| 7 | Grab | `grab_constraint.gd` | about 5 particles, 24x/tick | no (arrays filled on press) | normalize when capped | stiffness `pow` per call |
| 8 | Boundary projection | `project_bounds` | particles, 24x + 4x/tick | no | none | about half of calls change nothing [M] |
| 9 | Body AABBs | `SoftBody2D.update_bounds` | particles, 4x/tick | no | min/max | none significant |
| 10 | Broad phase | AABB test inside `solve_body_pair` and `recover_embedded` | all body pairs | no | `Rect2.intersects` | **same pairs tested 3x per substep (5x when recovery repeats), each behind a function call** |
| 11 | Particle contacts | `solve_body_pair` | particles of a (zone test), then all of b | no | squared distance; `sqrt` on hit | all of b scanned for each zone particle |
| 12 | Edge-skin | `resolve_shell_contacts` | candidates x (all edges for inside test + 6 edges) | no (buffer, 256 entries) | crossing count, point-segment | b particles can be listed more than once |
| 13 | Penetration recovery | `recover_embedded` | ordered pairs, particles of a; all edges of b for positives | no | native point-in-polygon, then crossing count and closest point | second pass revisits every pair |
| 14 | Safety and derived | `is_state_finite`, `update_derived` | particles, 4 passes, 1x/tick | no | `atan2` | minor |
| 15 | Create / remove | `build`, `add_body`, `remove_body`, `_recover` | particles / bodies | **yes**, event only | `build`: trig | not hot |
| 16 | Spawn check (gameplay) | `JellyLab.is_spawn_position_valid` | bodies x edges, up to 24 candidates | event only | native polygon and segment calls | not hot |

"No allocation" is from code reading. SESSION-004 saw no object or static-memory growth [R]; allocator activity inside the engine was not traced [U]. No dictionaries are used in the physics hot path [C].

### 2.3 Behaviour details that any optimization or port must keep or change deliberately [C]

- **Order dependence.** Contacts are Gauss-Seidel in `bodies` array order; results depend on spawn order.
- **Stale AABBs.** Boxes are computed once per substep before the contact pass; later corrections do not update them.
- **Edge-skin asymmetry.** For a pair (a, b), each particle of a is listed once, but a particle of b is listed once for every close particle of a, so it can be corrected several times (`solve_body_pair`).
- **Silent cap.** `ShellBuffer` drops candidates beyond 256. Peak seen: 75 [M].
- **Maximum speed depends on substeps.** The clamp is one particle radius per substep: about 7.33 px x 4 x 60 = 1,760 px/s.
- **Mixed precision.** `Vector2` components are 32-bit; GDScript scalar maths is 64-bit.
- `ShellBuffer.clear()` keeps references to bodies until entries are overwritten (harmless today).

---

## 3. Complexity

B bodies, P particles each (20), N = B·P, S = 4 substeps, I = 6 iterations, R = recovery passes (1 or 2), K = body pairs with overlapping AABBs, Z = particles inside a pair's contact zone.

### 3.1 Configurations [C]

| Configuration | B | N | Edges (= N) | Constraints (edge + bend + area + shape) | Body pairs |
|---|---:|---:|---:|---:|---:|
| Small | 4 | 80 | 80 | 168 | 6 |
| Typical | 8 | 160 | 160 | 336 | 28 |
| Stress | 16 | 320 | 320 | 672 | 120 |
| Extended | 24 | 480 | 480 | 1,008 | 276 |
| Target | 32 | 640 | 640 | 1,344 | 496 |

The game currently caps at 16 (`JellyLab.max_jellies`). 24 and 32 were built directly in the world for measurement. The settled 32-jelly test pile fits the 854 px view (top at y = 97) with little room left [M].

### 3.2 Per subsystem

| Subsystem | Loop bound per tick | Order | Cost driver | Right for 32? |
|---|---|---|---|---|
| Integrate, bounds response | 2·S·N, S·N | O(N) | constant factor | yes |
| Bending, shape | S·N, 3·S·N | O(N) | constant factor | yes |
| Edges | S·I·N | O(N) | **repetition (24x) x interpreter cost** | algorithm yes, GDScript no |
| Area | 2·S·I·N | O(N) | **repetition x interpreter cost** | algorithm yes, GDScript no |
| Projection (iterations) | S·I·N | O(N) | repetition; mostly no-ops | yes, with fusion |
| Grab | S·I·5 | O(1) | negligible | yes |
| AABB update, finite/derived | S·N, 4N | O(N) | negligible | yes |
| Broad phase | S·(1 + 2R)·B(B−1)/2 | **O(B²)** | call overhead on rejected pairs | tests yes, calls no |
| Particle contacts | S·(K·P zone tests + Z·P checks) | O(K·P + Z·P); about O(B·P²) worst in a pile since K, Z grow with B | constant factor | yes natively |
| Edge-skin | S·candidates·(P + 6) | small | negligible | yes |
| Recovery | S·R·(2K·P) zone tests; native test on survivors; P edges per positive | O(K·P) plus rare O(P) | **rejection loop**, then repeat passes | yes natively |

K grows linearly with B in a pile, so only the broad phase is truly quadratic. Per tick at 496 pairs it is 5,952 trivial tests: negligible natively, a few milliseconds when each is a GDScript call.

### 3.3 Measured work per tick [M]

Deterministic counts, 120 ticks after 480 settle ticks, pile layout of `tests/profile_step_phases.gd`. "d" = bottom jelly dragged. Instrumented and untouched copies ended in **identical state hashes in all 14 cases**.

| Per tick | 4 | 8 | 16 | 24 | 32 | 32 d |
|---|---:|---:|---:|---:|---:|---:|
| Broad-phase pair calls (contacts) | 24 | 112 | 480 | 1,104 | 1,984 | 1,984 |
| ... with overlapping AABBs | 1 | 48 | 124 | 208 | 300 | 237 |
| Recovery calls | 48 | 224 | 960 | 2,208 | 3,968 | 5,811 |
| ... with overlapping AABBs | 2 | 96 | 248 | 416 | 600 | 692 |
| Particle-particle distance checks | 21 | 3,280 | 9,680 | 16,448 | 24,303 | 19,862 |
| Contacts resolved | 1 | 228 | 668 | 1,199 | 1,739 | 1,049 |
| Recovery particle zone tests | 41 | 1,920 | 4,960 | 8,320 | 12,000 | 13,845 |
| Native point-in-polygon calls | 0 | 68 | 120 | 222 | 387 | 720 |
| Particles actually recovered | 0 | 0 | 0 | 0 | 0 | 4.1 |
| Edge-skin candidates | 0 | 0 | 0 | 0 | 0 | 61 |
| `project_bounds` calls | 112 | 224 | 448 | 672 | 896 | 896 |
| ... that changed nothing | 16 | 96 | 224 | 344 | 512 | 615 |
| Particle movement, mean px/substep | 0.001 | 0.002 | 0.003 | 0.005 | 0.003 | 1.40 |

The closest-edge search over all edges ran for at most about 4 particles per tick, so it is not a cost.

---

## 4. Collision system

### 4.1 Current pipeline [C]

Per substep: refresh AABBs → particle circle contacts for every pair (which also collects edge-skin candidates) → edge-skin push-out → up to two rounds of penetration recovery over every ordered pair → boundary projection. Each stage exists because of a measured failure (SESSION-003); recovery and edge-skin together took the collision suite from 35 failing checks to 0 [R]. **Do not replace them with a faster broad phase alone.**

### 4.2 Where the contact time goes [M][E]

Desktop unit costs (`micro.gd`, `micro2.gd`, two runs agreeing within a few percent; empty-call baseline subtracted):

| Operation | µs |
|---|---:|
| `solve_body_pair`, AABBs apart | 0.34 |
| `recover_embedded`, AABBs apart | 0.41 |
| `solve_body_pair`, overlap, no particle in zone | 1.35 |
| `recover_embedded`, overlap, no particle in zone | 3.07 |
| 20 x read + `has_point` | 0.71 |
| 20 x read + two `is_finite` + `has_point` (current order) | 1.95 |
| One distance check (derived: (3.69 − 1.35) / 40) | ≈0.058 |
| Native `is_point_in_polygon`, 20-gon | 0.15–0.17 |
| The same test as a GDScript crossing loop | 1.65 |
| `project_bounds`, nothing to fix | 2.2 |
| `update_bounds` | 0.99 |
| `iteration_stiffness` | 0.25 |
| Edge solve / area solve, one body | 4.4 / 4.6 |

Applied to the settled counts at 32 jellies (recovery phase 4.06 ms): about 1.4 ms rejecting non-overlapping calls, about 1.8 ms in the zone-rejection loop, under 0.1 ms in the native test [E]. At 16 jellies the same model gives 1.07 ms against 1.24 ms measured [E].

Consequences:
- Replacing the native pre-filter with GDScript would be about 10x slower per call [M].
- A cheaper pre-check before the native call (SESSION-004 recommendation 2) can save at most about 0.1 ms. A bounding circle would remove 84% of native calls at 16 settled and 31% when dragging, with no recovered particle missed [M], but the calls are already cheap. **Not recommended.**

### 4.3 Broad-phase and narrow-phase alternatives

Counts per substep at 32 settled [M]: 496 body pairs, 75 overlapping, about 304 zone particles, about 6,100 distance checks, about 435 contacts. Comparisons in rows D and E are **per tick** (4 substeps).

| Option | Expected complexity | Fit for small deforming rings | Memory | Update cost | Mobile | Correctness risk / same behaviour? | Verdict |
|---|---|---|---|---|---|---|---|
| **Current + pair list built once per substep** | B(B−1)/2 once instead of 3–5x | very good | ≤496 pairs | trivial | good | none: uses the same AABBs. **Exact** | **Do** |
| A. Uniform grid / hash (cell = contact distance) | O(N) build + local queries; about 809 candidates [M] | fair; recovery needs polygon containment, which a particle grid does not answer | grid + lists | rebuild every substep | dictionary-based version in GDScript would likely cost more than it saves [H] | candidate order differs unless sorted back to (a, b, i, j). Not identical by default | No |
| B. Sweep-and-prune over bodies | O(B log B + K) | fair; narrow tall arena favours the y axis | small | sort per substep | little to gain at B ≤ 32 | order must be restored; exact if sorted | Not needed |
| C. Bounding-volume hierarchy | O(B log B) | poor: everything moves every substep | tree | refit or rebuild | overhead exceeds 496 tests [H] | order must be restored | No |
| D. Per-body arc boxes (4 arcs of 5) | box tests + about half the checks | good for rings; also serves recovery and edge-skin | 4 boxes per body | 1 pass per body per substep | modest gain: 4,861 box + 6,698 checks vs 24,303 [M] | boxes go stale within the pass: a few hits missed (≤0.12 per tick) without a margin [M] | Native only, later |
| E. Hybrid: filter b's particles to a's zone | filter P + Z·Z' | good | scratch list | per overlapping pair | about 5,300 checks + 6,000 filter tests vs 24,303 [M]; about 0.9 ms of 22.4 ms [E] | same staleness (≤0.04 missed per tick) unless margin or fresh test | Optional, needs margin |

**Is a grid justified?** No. The counts are small enough that the cost is the language, not the number of candidates. Natively, 6,000 distance checks per substep is minor [H]. Revisit only if particle counts or body counts grow several-fold.

### 4.4 Other collision phases

- **Duplicate processing:** each unordered pair gets one particle pass; recovery runs in both directions by design. The only duplicate is the edge-skin listing described in 2.3.
- **Scheduling:** one contact pass per substep. Two full passes were measured at about +45% on the 10-jelly tick and rejected (SESSION-003) [R]. Changing the schedule changes behaviour.
- **Edge-skin:** 0–1.4% of the tick [M][R]. Leave it. Its windowed edge search is already an optimization.
- **Recovery repeat passes:** while dragging, a second full pass runs in about 35% of substeps at 16 and 46% at 32 [M]. A pair only needs rechecking if one of its bodies changed since it was last checked (opportunity A3).
- **Reuse of candidates across substeps:** particles can move one radius per substep, plus corrections. A cached list would need a margin and invalidation; not worth the complexity at this size [H].

---

## 5. Constraint solver

| Topic | Finding |
|---|---|
| Verlet | Cheap (about 3% of tick). Stable and simple. No reason to change [R] |
| Ordering | bend, shape (once per substep) → [edges, area, grab, projection] x6 → contacts. Contacts run once against six internal passes; SESSION-003 found contact scheduling decisive for tangling [R] |
| Edges | Already the analytic two-particle projection. A ring could be solved directly (cyclic tridiagonal), which converges differently: a behaviour change with no measured need |
| Area | Global analytic projection, 20–30% of the tick [R][M]. Running it less often changes how jellies squash |
| Shape matching | Closed-form rotation; efficient |
| Batching | Edges could be graph-coloured (even/odd) for SIMD. This changes Gauss-Seidel order, so results differ |
| Between iterations | Nothing is recomputed needlessly except `pow` (stiffness) and no-op projections |
| Independence | **Bodies do not interact in steps 1–2 of a substep** [C]. Their work can run in any order, or in parallel, with identical results. The shared debug contact buffer is the only exception |

**Iterations and substeps.** Fewer iterations is the largest single lever on paper: edges, area and iteration projection are about half the tick (54% at 16 and 48% at 32, desktop [M]). It is not free:
- the stiffness conversion is exact only for one isolated constraint; coupled edge and area constraints will converge differently;
- boundary and grab behaviour inside the loop changes;
- contacts rely on internal constraints holding the outline; tangling resistance has **never been tested below 6 iterations** [U];
- `tests/run_tests.gd` checks only that 1 and 20 iterations stay finite and in bounds, not that they look right [C].

Changing **substeps** is riskier: per-substep stiffness, friction, recovery cap and maximum speed all change, so the material needs retuning.

**Adaptive iterations** (fewer for bodies that are barely deforming) is possible per body because of the independence above. Benefit is bounded by the iteration phases, applies mostly to calm scenes, and can make jellies visibly change firmness when they switch. Needs a quality metric first.

**XPBD** would make stiffness largely independent of iteration count and time step, which would make such tuning safer. It does not make an iteration cheaper (it adds per-constraint state). It is a quality and tunability change, not a performance fix. A "many substeps, one iteration" scheme would multiply contact passes, which are the growing cost here [H].

---

## 6. Memory and data layout

| Data | Current | Assessment |
|---|---|---|
| Bodies | `Array[SoftBody2D]` of `RefCounted` | fine |
| Particles | per body: `PackedVector2Array` positions, previous, rest offsets, gradients; `PackedFloat32Array` inverse masses | already contiguous; no per-particle objects |
| Constraints | per body: two index arrays and rest lengths, twice (edges, bend) | redundant for a fixed ring |
| Edges | implicit `(i, i+1)` | fine |
| Collision candidates | `ShellBuffer` (preallocated; two untyped `Array`s of body refs) | refcount and Variant traffic; small volume |
| Temporary geometry | area gradients reused; renderer buffers reused | good |
| Renderer-facing state | live arrays; renderer duplicates positions on redraw | fine |
| Hot-loop access | arrays aliased into locals; `is_state_finite`, `translate`, `mean_step_speed` use property access | minor |

Footprint is about 1.2 KB of particle and constraint data per body, about 38 KB at 32 bodies [C]. This fits in or near first-level cache, so **cache locality is not a current bottleneck** [H]; interpreter dispatch and typed-value overhead are.

### Possible Rust layout

```
World
  bodies:  Vec<Body { first, count, particle_radius, winding, rest_area, params, aabb, centroid, rotation }>
  pos:     Vec<f32x2>   // or pos_x, pos_y
  prev:    Vec<f32x2>
  inv_mass:Vec<f32>
  rest:    Vec<f32x2>
  edge_rest, bend_rest: Vec<f32>       // indices implicit for rings
  scratch: gradients, pair list, shell candidates (reused)
```

| Change | Kind |
|---|---|
| One contiguous world buffer with body ranges | memory layout |
| Implicit ring indices (drop `constraint_indices`) | layout; keep explicit indices only if non-ring topologies are planned |
| `x[]`, `y[]` split for SIMD (integrate, shape, area apply, bounds) | layout; sequential distance constraints gain little |
| Pair list once per substep; dirty-pair recovery; arc boxes | **algorithmic** |
| Parallel per-body solve | scheduling |
| Compiled code | runtime |

---

## 7. Profiling evidence

### 7.1 Galaxy M52, debug build, settled, µs per tick [R, SESSION-004]

| Phase | 4 | 8 | 10 | 12 | 16 |
|---|---:|---:|---:|---:|---:|
| area | 903 | 1914 | 2355 | 2723 | 3649 |
| edges | 835 | 1773 | 2176 | 2523 | 3394 |
| pair pass | 43 | 808 | 1187 | 1506 | 2357 |
| penetration recovery | 59 | 800 | 1120 | 1469 | 2290 |
| projection (iterations) | 386 | 768 | 938 | 1085 | 1439 |
| shape matching | 191 | 422 | 507 | 570 | 765 |
| bending | 142 | 322 | 378 | 425 | 570 |
| integrate | 128 | 278 | 339 | 379 | 507 |
| bounds response | 126 | 246 | 294 | 316 | 408 |
| projection (contacts) | 57 | 124 | 156 | 174 | 230 |
| finite + derived | 52 | 115 | 141 | 154 | 205 |
| update_bounds | 34 | 75 | 86 | 98 | 130 |
| grab, edge-skin | 21 | 36 | 37 | 27 | 28 |
| **Total tick (mean)** | **3044** | **7815** | **9870** | **11616** | **16192** |
| p95 / max | 3165 / 9709 | 8159 / 43330 | 11388 / 55570 | 11925 / 17662 | 16670 / 21676 |

SESSION-005's separate runs on the same phone agree: about 3.2, 7.3–7.6, 9.3–9.7, 11.4–11.6 and 15.7 ms [R].

### 7.2 Desktop, this audit, headless, mean µs per tick [M]

| Phase | 16 | 24 | 32 | 32 dragging |
|---|---:|---:|---:|---:|
| area | 2168 | 3245 | 4586 | 4369 |
| edges | 1928 | 2890 | 4112 | 3894 |
| penetration recovery | 1243 | 2373 | 4058 | 5086 |
| pair pass | 1217 | 2244 | 3748 | 3020 |
| projection (iterations) | 997 | 1470 | 2030 | 1963 |
| shape, bend, integrate, bounds | 1389 | 2055 | 2911 | 2694 |
| other | 472 | 689 | 970 | 1227 |
| **Total** | **9414** | **14966** | **22415** | **22253** |
| p95 | 12387 | 21626 | 30621 | 29765 |
| Contact share | 29% | 33% | 37% | 40% |

Replica totals matched a control world on the real `step()` within 2% [M]. 16 jellies agrees with SESSION-004's 9.1 ms [R].

### 7.3 Reading the evidence

- **Largest absolute costs:** area and edges (44% together on the phone at 16) [R].
- **Fastest growing:** pair pass and recovery (phone, 4→16 jellies: 55x and 39x, against 4x for area) [R]; desktop 16→32: 3.1x and 3.3x [M].
- **Removable by early-outs, exactly:** rejected broad-phase calls, redundant `is_finite` checks, unnecessary repeat-recovery pairs, repeated `pow`, hidden-overlay contact recording.
- **Better algorithm:** only the contact bookkeeping; the internal solver is already linear.
- **Unlikely to improve from a language change alone:** render script and draw-call cost (unless the renderer moves too), engine render-server time, the already-native polygon test, and the 8-step catch-up policy.
- **Settled equals active** because nothing sleeps [R].
- **Unexplained:** single phone ticks of 43–76 ms [R][U].

### 7.4 Experiments run for this audit

All in a scratch copy; Godot 4.7.2 editor binary, headless, Windows desktop.

| Experiment | Purpose | Result |
|---|---|---|
| Operation counters added to a copy of `collision_solver.gd`, run beside an untouched copy | find what the contact phases actually do | section 3.3; state hashes identical |
| `micro.gd`, `micro2.gd` unit costs, 2 runs each | split phase time into causes | section 4.2 |
| Existing `profile_step_phases.gd -- counts=16,24,32 ticks=300` | no data existed beyond 16 | section 7.2 |

Not measured: anything on the phone, release builds, native code, threading, iteration-count quality.

---

## 8. Optimization opportunities

Benefits are desktop, derived from section 4.2 [E] unless stated. They overlap and should not be simply added across categories.

### 8.1 Algorithmic

| ID | Subsystem / current → proposed | Expected benefit | Complexity | Risk / effort | GDScript? | Extra from Rust | Validation |
|---|---|---|---|---|---|---|---|
| **A1** | Broad phase: each stage tests all pairs through a function call → build the overlapping-pair list once per substep and reuse it | ≈0.4 ms at 16, ≈1.7 ms at 32 | (1+2R)·pairs calls → pairs inline tests + (1+2R)·K calls | Low / low. Exact (same AABBs, same order) | yes | small | identical state hash; suites; phases |
| **A2** | Recovery rejection: `is_finite` before zone test → zone test first | ≈0.3 ms at 16, ≈0.7 ms at 32 | same order, lower constant | Low / very low. Exact | yes | none (compiler does it) | identical hash; NaN case (collision group 9) |
| **A3** | Repeat recovery: every pair → only pairs with a body modified since last checked | active scenes only: up to ≈0.35 ms at 16, ≈1.6 ms at 32 dragging (overlaps A1, A2) | 2K → dirty pairs | Medium / low. Exact if tracking is correct | yes | small | identical hash over drag matrix |
| **A4** | Pair narrow phase: all of b → b particles near a, or arc boxes | ≈0.35 ms at 16, ≈0.9 ms at 32 | Z·P → P + Z·Z' | Medium / medium. Needs a margin to stay equivalent | yes | modest | missed-contact counter = 0; suites |
| — | Spatial grid, BVH, SAP, bounding-circle pre-check | not justified (4.2, 4.3) | | | | | |

### 8.2 Data layout and constant factors

| ID | Subsystem / current → proposed | Expected benefit | Complexity | Risk / effort | GDScript? | Extra from Rust | Validation |
|---|---|---|---|---|---|---|---|
| **D1** | `pow` per body per iteration → compute once per body per tick | ≈0.2 ms at 16, ≈0.4 ms at 32 | fewer calls | Low / low. Exact | yes | none | identical hash; live panel edits |
| **D2** | Contact points recorded with overlay hidden → only when visible | ≈0.1 ms | — | Low / low. Physics exact | yes | none | hash; overlay check |
| **D3** | Generic index-array constraints, per-particle inverse mass → ring-specialized loops | not quantified; targets 40%+ of tick | same order | Medium / medium. Rearranged arithmetic is not bit-identical; pinning support must stay | yes | subsumed by native layout | tolerance comparison; suites; feel |
| **D4** | Separate projection pass → fused into area apply loop for non-grabbed bodies | not quantified; the no-op pass costs ≈0.9 ms at 16, only partly removable | one pass fewer | Medium / medium. Exact only if per-particle order is kept | yes | small | identical hash |

SESSION-004's idea of skipping projection when a body's AABB is inside the walls is **not exact as written**: `aabb` is not updated during the iterations, and computing fresh bounds (0.99 µs) costs close to half of the projection it would skip (2.2 µs).

### 8.3 Scheduling and simulation

| ID | Subsystem / current → proposed | Expected benefit | Complexity | Risk / effort | GDScript? | Extra from Rust | Validation |
|---|---|---|---|---|---|---|---|
| **S1** | Serial per-body solve → one task per body (steps 1–2) | upper bound with 4 threads: ≈2.1x at 16, ≈1.9x at 32 (Amdahl on 70% / 62% share); real value unmeasured | same work | Medium / medium. Exact in principle | possible with `WorkerThreadPool`; overhead and scaling unknown | large: cheap threads (not on single-threaded Web) | identical hash; phone timing; thermals |
| **S2** | No sleeping → sleep calm islands | large for settled scenes, **zero for active targets** | skips work | High / medium. Wake-up, creeping piles (≈0.03 px/tick jitter [R]) | yes | same | new tests; collision suite; playtest |
| **S3** | Fixed 6 iterations → fewer, or adaptive per body | bounded by iteration share (about half) | linear in I | **High** / medium. Firmness, tangling | yes | same | quality metrics, collision suite, playtest |
| **S4** | Up to 8 catch-up steps → cap at 2–3 | with a cap of 2 at 16 on the phone, ≈7 FPS could become ≈20 FPS at about 70% game speed [E] | caps work per frame | Low / very low. Slow motion instead of stutter | project setting | — | phone run; owner judgement |
| **S5** | 20 particles → 16 | internal work scales with P (about 20% less of it) [C]; contacts less predictable | O(N) | High / low to try. Changes collision radius (7.3→8.9 px), maximum speed, look | parameter | same | screenshots, suites, playtest |

### 8.4 Language and runtime

| ID | Subsystem / current → proposed | Expected benefit | Complexity | Risk / effort | GDScript? | Extra from Rust | Validation |
|---|---|---|---|---|---|---|---|
| **L1** | Build: debug export → release export (no code change; what players would run) | **unmeasured** [U] | unchanged | none / very low | yes | — | section 14 experiment |
| **L2** | Physics core: interpreted GDScript → compiled | required factor in section 10; actual speed-up unmeasured [U] | unchanged | high / high | no | this is the Rust change | kernel benchmark, phase parity, suites, phone |
| **L3** | Renderer: GDScript mesh building → cheaper or native (separate audit) | required for 24 and 32 (section 10) | likely unchanged [H] | medium / medium | partly | possible for mesh building | render profiling, pixel tests |

### 8.5 Top five

1. **L2, native physics core** — the only route in view to the 24 and 32 physics targets; gate it on a benchmark.
2. **A1 + A2 + D1** — exact, small, immediately verifiable; about 9–13% together [E].
3. **S1, per-body parallel solve** — exact, covers the majority of the tick; matters in GDScript or Rust.
4. **A3 + A4** — contact work that grows fastest in active scenes.
5. **S4, catch-up cap** — one setting that removes the worst collapse while the rest is built (owner's call on slow motion).

Rendering (L3) is not a physics optimization but gates the targets.

---

## 9. Rust migration assessment

### 9.1 Layering

| Layer | Contents | Recommendation |
|---|---|---|
| Pure physics core | state, integrator, constraints, collision, grab maths, step schedule | **Rust**, when approved |
| Godot integration | node that owns the core, converts parameters, publishes state | thin Rust adapter behind the existing `SoftBodyWorld` interface |
| Gameplay | spawn rules, input, future merging | GDScript |
| Rendering | spline, fill, face, invalidation | GDScript now; mesh building is a later native candidate |
| Audio and UI | panel, HUD | GDScript |

### 9.2 Architecture choice

| Option | For | Against |
|---|---|---|
| **Standalone Rust library + thin GDExtension adapter** (recommended) | tests and benchmarks with `cargo` without Godot, including on the phone; insulated from binding changes; clear boundary | two crates, some conversion code |
| GDExtension with the simulation inside | less boilerplate at first | tied to the binding; harder to test and benchmark |
| Port individual hot functions only | small steps | many boundary crossings per tick; passing packed arrays in and out fights the shared-array model; contact code would still be interpreted |
| Custom engine module | no FFI layer | custom engine and export-template builds |
| godot-cpp instead of Rust | Godot-maintained binding | C++; not requested, noted as the fallback if Rust platform support disappoints |

**Boundary:** coarse. One `step(dt)` call per tick. Commands: add, remove, rebuild, parameters, grab begin/target/release. Output: positions, previous positions and derived values, copied once per tick (about 10 KB at 32 bodies).

**Coupling to handle** [C]: the renderer, debug draw and spawn check read `SoftBody2D` fields directly; tests also **write** them and call `CollisionSolver` functions statically. Keep the GDScript solver as a selectable reference backend until parity is shown.

**Parity:** bit-identical results across GDScript and Rust should not be expected (mixed 32/64-bit maths, compiler and ARM differences) [H]. Compare single phases from identical input states within a tolerance, then run the behaviour and collision suites on the native backend.

### 9.3 Platforms [X unless marked]

| Item | Status |
|---|---|
| Bindings | godot-rust (gdext). Changelog: v0.5.6 dated 22 November 2026; `api-4-7` added in v0.5.4 (June 2026); minimum Rust 1.94 on master. License MPL-2.0. README: usable for games, occasional breaking changes, "experimental support" for Wasm, Android and iOS |
| Godot 4.7.2 | Extensions load when the runtime version is at least the API version they were built against |
| Windows x86-64 | Mainstream path. Locally: rustc 1.95.0, MSVC target installed [M] |
| Android ARM64 | Marked experimental. Needs an NDK and linker setup; **no NDK, ARM target or cargo-ndk found locally** [M]. Google Play requires 16 KB page support for apps targeting Android 15+; the page states updates without it are blocked from 1 February 2027. NDK r28+ aligns by default; older ones need linker flags. The godot-rust example uses NDK 23, so check this explicitly |
| iOS ARM64 | Experimental. Needs macOS and Xcode (a Windows machine cannot build it), library packaged as a framework |
| Web | Experimental. Nightly Rust, `wasm32-unknown-emscripten`, `-Zbuild-std`, Emscripten 3.1.74 recommended, `api-custom`; separate threaded and non-threaded binaries; panics abort. Godot requires "Extensions Support", which needs cross-origin isolation headers on the host. The local 4.7.2 templates include `web_dlink_*` variants [M]; `emcc` not installed [M]. **Highest risk platform** |
| CI | None in the repository [M]. Native code means a build matrix (Windows, Android, later iOS on a Mac runner, Web) and versioned binaries |
| Project rule | `CLAUDE.md` forbids GDExtension without explicit owner approval |

Native code does not by itself fix algorithms: a port should include A1–A3, and the O(B²) structure and iteration counts remain.

---

## 10. Performance targets

Phone estimates scale this audit's desktop totals by the SESSION-004 ratios (about 1.76x internal, 1.9x contact) [E]. Render script uses the SESSION-005 all-redrawn rows, about 0.5 ms per jelly [E from R]. Render-server time (about 2.5–7 ms on this phone, partly VSync waiting) is shown as an assumed 3 ms [H].

| Active jellies | Physics now (phone) | Render script now | Left for physics in 16.7 ms | Needed |
|---:|---:|---:|---:|---|
| 16 | 15.7–16.2 ms [R] | 8.3–8.8 ms [R] | ≈5 ms | physics ≈3x faster |
| 24 | ≈27 ms [E] | ≈12.4 ms [E] | ≈1 ms | renderer ≥1.5x **and** physics ≈5x or more |
| 32 | ≈41 ms [E] | ≈16.4 ms [E] | none | renderer ≈2x **and** physics ≈7x (for under 6 ms) |

| Combination | 16 | 24 | 32 |
|---|---|---|---|
| Exact GDScript fixes (≈10–13%) | no | no | no |
| Plus GDScript threading (combined bound ≈2.3x at 16) | unlikely: needs ≈3x [E] | no | no |
| Native core + fixes | likely [H] | physics plausible [H]; renderer work needed | physics plausible [H]; renderer work required |
| Reduced particles or iterations | helps, with visible trade-offs | not enough alone | not enough alone |

**Is 32 realistic with 20 particles, this contact model and this look?** For physics, plausibly. One 32-jelly tick is on the order of 110,000 inner-loop iterations (about 15,000 edge solves, 15,000 area particle updates and 18,000 projection tests, plus 24,000 distance checks and the rest) [M][C]. A 6 ms budget allows about 55 ns for each, which is generous for compiled float code [H], against about 220 ns per edge constraint in desktop GDScript today [M]. This is an argument for running a benchmark, not proof. For the whole frame at 60 FPS, **not with the current renderer**. Gameplay also caps at 16 and 32 jellies nearly fill the screen, so confirm that 32 is a real design need.

A release build could lower every "needed" factor [U].

---

## 11. Recommended target architecture

```
GDScript   JellyLab / gameplay / UI / audio
              │ commands                    ▲ positions, derived state (once per tick)
GDScript   SoftBodyWorld facade ── backend switch ── GDScript reference solver
              │
Rust       jelly_gdext (thin adapter)
              │
Rust       jelly_core (no Godot dependency): flat world buffers, step schedule,
           pair list once per substep, dirty-pair recovery, optional per-body threads
GDScript   JellyRenderer (reads published state; native mesh builder considered separately)
```

Web: keep the GDScript backend available until native Web is proven, accepting a lower jelly limit there. The cost is maintaining two solvers.

## 12. Staged plan (each stage needs approval)

| Stage | Work | Exit criterion |
|---|---|---|
| 0 | Release-versus-debug device measurement (section 14); owner decisions | real baseline and required factors |
| 1 | A1, A2, D1, D2 in GDScript, one at a time | identical state hash per change; all suites pass; measured gain |
| 2 | Disposable Rust kernel benchmark (edges + area + projection, then pair pass) on the phone, no Godot | measured ratio against the stage-0 factors: go / no-go |
| 3 | Rendering audit and plan (can run in parallel from stage 0) | render budget for 24/32 |
| 4 | `jelly_core` + adapter on Windows and Android behind the switch | phase parity within tolerance; behaviour and collision suites; phone targets |
| 5 | A3/A4/D-layout and threading, only as measurements demand | targets met with thermals checked |
| 6 | Web and iOS | separate go / no-go |

## 13. Risks, unknowns, discrepancies and decisions

### Risks
- Native Web support may not be viable; two backends may diverge.
- Contact behaviour is chaotic and order-dependent; "looks the same" needs tolerance-based tests and a playtest, which has never been done [R].
- The collision suite covers identical jellies in one drag pattern [R]; mixed sizes (needed for merging) are untested.
- The borderline speed check in collision test 5 is a poor discriminator [R].
- Native toolchain, 16 KB page alignment and iOS hardware add maintenance cost.

### Unknowns
Release-build speed; native speed on this workload; GDScript threading cost; quality below 6 iterations; 24/32 jellies on the phone; thermal behaviour; cause of 43–76 ms hitches; real render-server cost; the NDK Godot 4.7 expects; Web and iOS performance.

### Documentation that contradicts the implementation

| Document | Says | Actual |
|---|---|---|
| `collision_solver.gd` comment, `soft-body-architecture.md`, SESSION-003 §9, SESSION-004 §7 | native `is_point_in_polygon` triangulates (and may allocate) | Godot 4.7.2 casts a ray and counts crossings, without triangulating or heap allocation [X]. The observed false positives remain real; a ray passing through a vertex is a likely cause [H]. The confirmation step is still warranted |
| SESSION-004 §7, §9 | recovery cost tied to the native call; a pre-check would help | native call is a very small share [M][E] |
| SESSION-004 §9 | AABB-inside-walls skip gives identical results | AABB is stale during iterations [C] |
| `README.md` Known limitations | embedded particles are not pushed out; mobile performance not measured; rendering rebuilt per frame | recovery exists; phone profiled; invalidation exists (uncommitted) [C][R] |
| Header comments of `soft_body_world.gd`, `collision_solver.gd` | omit edge-skin (and recovery in the latter) | both run [C] |
| `parameters-reference.md` | rendering table | lacks `invalidation_enabled` [C] |
| `tests/device_profile.gd` | accepts any `counts=` | spawns through `JellyLab`, silently capped at 16 [C] |

### Owner decisions
1. Required jelly count, device floor and frame rate; is 32 a design requirement?
2. Approve or refuse GDExtension and Rust.
3. Is Web a first-release platform?
4. Must results stay bit-identical, or is "same feel within tolerance" acceptable?
5. May particle count or iterations change?
6. Slow motion or low frame rate under overload (S4)?

### External documentation consulted (2026-11-28)
Pages were read through a fetch helper that returns quotes and summaries.
- Godot 4.7.2 source: <https://raw.githubusercontent.com/godotengine/godot/4.7.2-stable/core/math/geometry_2d.h>
- Godot 4.7 docs: [Exporting for the Web](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_web.html), [GDExtension system](https://docs.godotengine.org/en/stable/engine_details/engine_api/gdextension/index.html), [What is GDExtension](https://docs.godotengine.org/en/stable/engine_details/engine_api/gdextension/what_is_gdextension.html), [About godot-cpp](https://docs.godotengine.org/en/stable/tutorials/scripting/cpp/about_godot_cpp.html)
- godot-rust book: [compatibility](https://godot-rust.github.io/book/toolchain/compatibility.html), [version selection](https://godot-rust.github.io/book/toolchain/godot-version.html), [Web](https://godot-rust.github.io/book/toolchain/export-web.html), [Android](https://godot-rust.github.io/book/toolchain/export-android.html), [macOS and iOS](https://godot-rust.github.io/book/toolchain/export-mac-and-ios.html)
- gdext repository: [Changelog](https://raw.githubusercontent.com/godot-rust/gdext/master/Changelog.md), [Cargo.toml](https://raw.githubusercontent.com/godot-rust/gdext/master/Cargo.toml), [ReadMe](https://raw.githubusercontent.com/godot-rust/gdext/master/ReadMe.md)
- Android: [16 KB page sizes](https://developer.android.com/guide/practices/page-sizes)

Remarks about XPBD and small-step schemes come from general background knowledge, not from sources consulted here.

## 14. Recommended next experiment

**Measure debug against release on the Galaxy M52 at 16, 24 and 32 jellies.**

- **Why:** every phone figure is from a debug build, 24 and 32 are extrapolated, and every "needed speed-up" in section 10 depends on both.
- **What:** in a scratch copy only, set `max_jellies` to 32 and the profiler's counts to 16, 24, 32; export one debug and one release APK of `tests/device_profile.tscn`; record physics tick (mean, p95, phases), render script and render-server time; run the pair twice in alternating order, noting power source and temperature.
- **Needs:** approval, the phone, and release signing configuration. A release build is not debuggable, so read results from logcat rather than the app's files.
- **Cost:** about an hour; no change to the repository.
- **Decision it informs:** how large the native and rendering efforts must be.
