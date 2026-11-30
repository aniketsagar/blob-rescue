# GDScript / Rust numerical parity

**Established:** checkpoint 2 (SESSION-008), 2026-11-30, Windows 11 x86-64, Godot 4.7.2.stable, rustc 1.95.0. **Scope:** the standalone core. Parity through the extension and in the game is covered in `RUST-PHYSICS-ENGINE.md`.

## 1. Result

**Passed.** Over 79 whole-step scenarios (64,450 ticks, 682,375 body-ticks) replayed without resynchronising:

- **Bit-identical on every tick:** particle positions, previous positions, derived velocities, inverse masses, centroids, bounding boxes, contact points, rest lengths, rest areas, particle radii, grab patches, and whether a grab is active. No count, length or state ever differed structurally, including which bodies were rebuilt.
- **Not bit-identical:**

| Value | Differing / compared | Largest difference |
|---|---:|---:|
| `rotation` (best-fit angle, 64-bit) | 13,058 / 683,306 | 4.4e-16 rad |
| rest offsets whose true value is zero | 2,445 / 37,492 | 4.8e-19 px |

So no scenario is "identical" in the strictest sense (each contains such values), but the largest difference anywhere is about 13 orders of magnitude below the 0.01 px acceptance tolerance.

**Single phase** (6,000 random cases, 36,000 recovery calls, 60,000 polygon tests): integration, boundary response and projection, bending, shape matching, edges, area, particle contacts including the edge-skin candidate list, edge skin, penetration recovery, grab, iteration stiffness and the point-in-polygon test are **identical**. Only `rotation` differed (102 of 252,000, ≤ 2.2e-16 rad).

Raw output: `docs/session-log/reports/SESSION-008-data/parity_full_windows.txt`. Run again at commit `34213cb` from a fresh clone, after the reference solver had moved into `GDScriptPhysicsBackend`: the same figures (`SESSION-014-data/parity_full_final.txt`).

## 2. Cause of the remaining differences

The Godot Windows build and Rust use different C maths libraries. Measured on 200,000 random inputs [M]:

| Function | Results that differ | Largest gap |
|---|---:|---:|
| `cos` | 5,925 | 29 units in the last place |
| `sin` | 6,109 | 9 |
| `atan2` | 170 | 1 |
| `pow` | 107 | 1 |

The large `cos`/`sin` gaps occur next to zero crossings: Godot returns `cos(TAU*5/20)` = 6.12303e-17 where Rust returns 6.12323e-17, which suggests the engine build uses x87 trigonometry [A].

**Why positions still match:** these values reach positions only after being narrowed to 32 bits, where a difference in the last place of a 64-bit number is far below one step.

**Limit of this argument:** it is not a proof. A 64-bit difference can, rarely, fall on a 32-bit rounding boundary and change one bit, after which a chaotic pile diverges. It did not happen in 27.5 million compared positions. If it ever did, the harness would show it as a late divergence with this cause.

## 3. Tolerances and verdict

Fixed in `RUST-PHYSICS-MIGRATION-PLAN.md` section 6 before any comparison: goal bit identity; acceptance ≤ 0.001 px per single phase and ≤ 0.01 px over the first 120 ticks of a full step, identical counts. The goal is met for all physical state and missed only for the two values above; acceptance is met by a wide margin.

## 4. How the comparison works

```
tests/parity/dump_traces.gd        drives the GDScript solver, records every operation
  └─ trace_writer.gd               and the full state after every tick
rust/jelly_physics_bench
  └─ src/bin/parity.rs             replays the operations on the Rust core and compares
tests/parity/run_parity.ps1        builds, records, replays, runs the negative control
```

```powershell
pwsh tests/parity/run_parity.ps1            # full set, about 8 minutes, ~460 MB of temporary traces
pwsh tests/parity/run_parity.ps1 -Quick     # about 2 minutes, ~120 MB
```

- The Rust side builds bodies and chooses grab patches itself, so those are compared too.
- Two values are identical when their bits match or both are NaN.
- **Negative control:** a second replay changes one input value by one unit in the last place. It must fail, and it does (49 million differing values, differences up to 2,885 px). This shows the comparison can fail, and how quickly a one-bit change grows.

## 5. Scenarios

| Group | Content |
|---|---|
| `piles` | 1, 2, 4, 8, 16, 24, 32 jellies: settle 480 ticks, drag the bottom jelly, release, settle 600 |
| `drags` | 12-jelly collision-suite pile, seeds 1-3 × pointer speeds 20, 40, 80, 160 px/tick |
| `lab` | 20 repeated rapid drags, every jelly dragged in turn, single drop, drop onto a stack, slow drag and 300 px pointer jump |
| `spawn` | 16 spawns at random spots including overlaps (3 seeds × 3 intervals), removals during a drag |
| `extremes` | 25 parameter and solver settings, including recovery off, edge skin off, 3 contact passes, a narrow arena |
| `mixed` | mixed radii, masses and particle counts; live parameter and mass edits; grab strength and limiter changes; rebuild of every body; different time steps including 1 s |
| `bad` | NaN and infinity injected mid-drag, coincident particles, pinned particles, zero mass, zero iterations and substeps, bodies spawned on top of each other |
| `fuzz` | 12 seeds of random spawns, removals, grabs, teleported particles and parameter edits |
| `phases` | each solver function alone, from identical random and recorded states |

The collision suite's own scenarios are covered by the `drags` and `lab` groups with the same positions, generator and pointer paths. Its spawn-spam test (which uses `JellyLab.spawn_random`) and the suite itself are run on the Rust backend at checkpoint 4.

## 6. Findings about the reference solver

- **NaN spreads between jellies [V, GDScript].** One non-finite particle in a 4-jelly pile rebuilds all four; a NaN x also reaches a jelly 300 px away at the same height. NaN passes every rejection comparison in `Rect2.intersects`, `has_point` and the pair pass. The port reproduces this. It is not fixed here, because the migration must not change behaviour.
- No mismatch needed a change to the Rust core: the first replay of the finished port passed.

## 7. Not covered

- Any platform other than Windows x86-64. The profiling experiment saw identical GDScript state hashes on Android ARM64 and desktop [R]; Rust on ARM64 has not been compared.
- Particle counts above 40, more than 32 bodies.
- Pathological NaN payload bits (any NaN equals any NaN here).
