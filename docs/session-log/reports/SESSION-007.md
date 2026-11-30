# SESSION-007: Rust migration, checkpoint 1 (standalone core)

## 1. Session Metadata
- Session: 007
- Date: 2026-11-30
- Objective: port the whole solver to a Rust crate that runs without Godot.
- Starting branch / commit: `feature/rust-physics-engine` / `e045e20`
- Ending commit: the commit containing this report (`feat(physics): implement standalone Rust soft-body core`)

## 2. Objective and Scope
- Intended outcome: crate `jelly_physics` with the full step schedule and tests.
- Acceptance criteria: compiles on its own; tests pass; no Godot dependency; GDScript untouched.
- Out of scope: parity with GDScript (checkpoint 2), GDExtension, any behaviour change.

## 3. Initial State
Checkpoint 0 committed. Godot 4.7.2 math sources (`vector2.{h,cpp}`, `rect2.h`, `geometry_2d.h`, `math_funcs.h`, `typedefs.h`, `variant_utility.cpp`) were read from the `4.7.2-stable` tag to mirror semantics.

## 4. Implementation Summary
- New: `rust/Cargo.toml`, `rust/Cargo.lock`, `rust/.gdignore`, `rust/jelly_physics/` (`math`, `params`, `body`, `integrator`, `constraints/`, `boundary`, `collision/` with the polygon test, `grab`, `world`, `probe`, `metrics`; tests). `.gitignore` ignores `rust/target/`.
- All 14 listed parts are ported: vector maths, body, Verlet, boundary response, bending, shape matching, edges, area, grab, particle contacts, edge skin, recovery, scheduling, world step.
- No third-party dependencies. `#![forbid(unsafe_code)]` in the library; one test uses `unsafe` for a counting allocator.
- About 2,450 lines of source, 1,270 of tests.

## 5. Architectural Decisions
- **D-007-1: mirror Godot's numeric types** (32-bit vectors, 64-bit scalars, narrowing at the same points; ternary min/max/clamp; Godot's normalise, Rect2 and polygon rules). Trade-off: some casts that idiomatic Rust would avoid.
- **D-007-2: implicit ring constraints** `(i, i+1)`, `(i, i+2)` in the original order instead of index arrays. Nothing in the project builds other topologies.
- **D-007-3: handles, not references.** `BodyId` is never reused; solve order is the vector order and can be changed with `set_order`.
- **D-007-4: zero-cost probe.** Phase timing is a generic parameter, absent from normal builds.
- **D-007-5: schedule unchanged**, including `iteration_stiffness` computed per body per iteration and the stale bounds during a contact pass.

## 6. Verification and Testing
| Check | Command / method | Result |
|---|---|---|
| Build and tests, debug profile | `cargo test` in `rust/` | PASS [V], 58/58 |
| Same, release profile | `cargo test --release` | PASS [V], 58/58 |
| Lints | `cargo clippy --all-targets -- -D warnings` | PASS [V] |
| Formatting | `cargo fmt` applied | done [V] |
| No heap allocation while stepping | `tests/no_alloc.rs`: 16 jellies, 300 dragged ticks | PASS [V], 0 allocations |
| Piles of 1, 2, 4, 8, 16, 24, 32 after 600 ticks | `tests/world.rs` | PASS [V]: finite, in bounds, no embedded particle, no crossing edge |
| Drag matrix (speeds 20-160, 3 seeds), 20 repeated drags | `tests/world.rs` | PASS [V] (pile jitter differs from the GDScript suite, which has its own generator) |
| GDScript unchanged | `git status` | PASS [V] |
| Parity with GDScript | | NOT RUN (checkpoint 2) |

Coverage asked for: integration, constraint stability, area, edges, particle collision, edge skin, recovery (including collision-suite group 9), grab, boundary projection, degenerate geometry, NaN and infinity, fast and repeated dragging, overlapping bodies, several jelly counts.

## 7. Issues and Limitations
- **Finding in the reference behaviour (not changed):** one NaN particle can spread to other jellies. NaN passes every rejection comparison in the bounds test and pair pass; a NaN x alone reaches any jelly sharing a height band. All contaminated bodies are then rebuilt at the same spot. The port reproduces this. Parity must confirm GDScript does the same.
- Four test mistakes found and corrected while writing the tests: floor height taken from a wrong document, and the wrong assumption that a NaN body stays isolated.
- The core rebuilds non-finite bodies itself; in Godot the facade's `_recover` will remain authoritative (checkpoint 4).

## 8. Git Checkpoint
Files: `rust/` (except `target/`), `.gitignore`, this report.

## 9. Next Steps
Checkpoint 2: parity harness and `RUST-PHYSICS-PARITY.md`.

## 10. Session Summary
The solver now exists as a dependency-free Rust crate that passes 58 behaviour tests and allocates nothing per step. Whether it matches the GDScript solver is not yet verified.
