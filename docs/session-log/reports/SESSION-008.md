# SESSION-008: Rust migration, checkpoint 2 (numerical parity)

## 1. Session Metadata
- Session: 008
- Date: 2026-11-30
- Objective: show whether the Rust core reproduces the GDScript solver.
- Starting branch / commit: `feature/rust-physics-engine` / `0ac60cf`
- Ending commit: the commit containing this report (`test(physics): establish GDScript and Rust parity`)

## 2. Objective and Scope
- Intended outcome: deterministic comparison harness and a parity report.
- Acceptance criteria: harness works; required scenarios within the tolerances fixed in checkpoint 0; differences documented; no known severe regression.
- Out of scope: Godot integration; changing the reference solver.

## 3. Initial State
Rust core with 58 tests, parity not examined.

## 4. Implementation Summary
- `tests/parity/dump_traces.gd`, `trace_writer.gd` (+ `.uid`), `run_parity.ps1`.
- New crate `rust/jelly_physics_bench`: `trace.rs`, `compare.rs`, `bin/parity.rs`.
- `Body::set_derived` added to the core, so single-phase cases can start from recorded derived state.
- `docs/architecture/RUST-PHYSICS-PARITY.md`; raw output in `SESSION-008-data/`.

## 5. Architectural Decisions
- **D-008-1: file traces, not a live bridge.** Parity needs no GDExtension and the same traces can later run on another platform.
- **D-008-2: whole-step replays never resynchronise;** single-phase cases resynchronise after every function.
- **D-008-3: compare bits,** report magnitudes per kind of value, and run a negative control every time.

## 6. Verification and Testing
| Check | Command / method | Result | Evidence |
|---|---|---|---|
| Full parity | `pwsh tests/parity/run_parity.ps1` | PASS [V]: 79 scenarios, 64,450 ticks, 0 structural mismatches, largest difference 4.4e-16; all positions bit-identical | `SESSION-008-data/parity_full_windows.txt` |
| Single phase | same run | PASS [V]: identical except `rotation` ≤ 2.2e-16 | same |
| Negative control (one value off by one ulp) | `parity <dir> --perturb` | detected [V], largest difference 2,885 px | same |
| Maths library comparison | one-off script, 200,000 inputs | [M] cos 5,925, sin 6,109, atan2 170, pow 107 results differ | parity doc §2 (script not in the repository) |
| NaN spreading in the reference | one-off script | [V] confirmed in GDScript | parity doc §6 (script not in the repository) |
| Staged tree alone (no uncommitted files): Rust tests | `cargo test --offline` on an export of the index | PASS [V], 58/58 | terminal |
| Staged tree alone: quick parity | `--import`, then `run_parity.ps1 -Quick` in the export | PASS [V], 52 scenarios, negative control detected | terminal |

## 7. Issues and Limitations
- Windows x86-64 only. ARM64 parity is unverified.
- `rotation` and zero-valued rest offsets are not bit-identical (different C maths libraries).
- Bit identity of positions is measured, not guaranteed.
- No change to the Rust solver was needed to pass.

## 8. Git Checkpoint
Files: `tests/parity/`, `rust/jelly_physics_bench/`, `rust/jelly_physics/src/body.rs`, `rust/Cargo.toml`, `rust/Cargo.lock`, the parity document, this report and its data. The staged tree was exported to an empty directory and built and tested there before committing; checkpoint 3 files present in the working tree are excluded.

## 9. Next Steps
Checkpoint 3: GDExtension adapter.

## 10. Session Summary
The Rust solver reproduces the GDScript solver's positions, velocities, bounds and contacts bit for bit on Windows across 79 scenarios and every function in isolation. Only a derived angle and zero-valued rest offsets differ, by less than 5e-16, because the two use different maths libraries.
