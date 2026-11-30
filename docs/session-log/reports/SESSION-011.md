# SESSION-011: Rust migration, checkpoint 5 (desktop benchmarks)

## 1. Session Metadata
- Session: 011
- Date: 2026-11-30 to 2026-12-01
- Objective: reproducible benchmarks of the Rust solver, and a comparison with GDScript.
- Starting branch / commit: `feature/rust-physics-engine` / `6a67bec`
- Ending commit: the commit containing this report (`perf(physics): add reproducible Rust physics benchmarks`)

## 2. Objective and Scope
- Intended outcome: standalone benchmark, in-engine comparison, soak test, raw results.
- Acceptance criteria: benchmarks run on their own; raw results kept; comparisons reproducible.
- Out of scope: optimisation; any phone measurement. **Nothing here says anything about phone performance.**

## 3. Initial State
Rust backend integrated and equal to the reference (SESSION-010).

## 4. Implementation Summary
- `rust/jelly_physics_bench/src/main.rs` (cases, per-phase timing, allocation count, soak) and `scenario.rs`.
- `tests/benchmark_backends.gd` + `.tscn`: the same scenarios through `SoftBodyWorld.step()` on either backend. It is a scene because release exports ignore `--script`.
- `docs/.gdignore`, so Godot no longer imports files under `docs/`.

### Commands
```powershell
cargo run --release --manifest-path rust/Cargo.toml -p jelly_physics_bench -- --jellies 16 --scenario settled
cargo run --release --manifest-path rust/Cargo.toml -p jelly_physics_bench -- --phases --csv out.csv        # everything
cargo run --release --manifest-path rust/Cargo.toml -p jelly_physics_bench -- --soak 600 --jellies 32
& $godot --headless --path . res://tests/benchmark_backends.tscn -- counts=4,8,16,24,32 csv=<file>
```
Scenarios: `settled` (pile at rest), `dragging` (bottom jelly pulled), `pile` (jellies dropped together: many simultaneous collisions), `chain` (one jelly thrown onto a settled pile). For the release-export run, a scratch copy of the project had this scene as main scene and was exported with "Windows Desktop", release.

## 5. Architectural Decisions
- **D-011-1: identical scenarios on both sides,** proven by a hash of the final particle state, so that all columns measure the same work.
- **D-011-2: report the whole step and the solver separately;** the difference is the cost of copying state across the boundary.

## 6. Verification and Testing

### 6.1 Conditions
Windows 11, Ryzen 7 5700G (8 cores), 27.9 GB, "Balanced" power plan, Chrome open (about 18% of one core). Rust 1.95.0, release profile (fat LTO). Some light commands (git status, checksums, an SDK query) ran during the editor-binary run and the soak; the standalone and release-export runs were done first.

### 6.2 Release export, median of 3 repeats, µs per 60 Hz tick [M]
"Step" is the whole `world.step()`; "solver" is the time inside the native solver.

| Scenario | Jellies | GDScript mean / P95 | Rust step mean / P95 / max | Rust solver mean | Standalone mean | Speed-up, step |
|---|---:|---|---|---:|---:|---:|
| settled | 4 | 1496 / 1570 | 65 / 73 / 136 | 50 | 50 | 23× |
| settled | 8 | 3683 / 4958 | 147 / 196 / 249 | 119 | 116 | 25× |
| settled | 16 | 7899 / 10718 | 290 / 328 / 416 | 244 | 240 | 27× |
| settled | 24 | 12646 / 17125 | 498 / 593 / 738 | 413 | 375 | 25× |
| settled | 32 | 17685 / 24119 | 626 / 679 / 810 | 536 | 532 | 28× |
| dragging | 4 | 1783 / 2331 | 70 / 79 / 152 | 54 | 55 | 25× |
| dragging | 8 | 3573 / 4793 | 144 / 180 / 242 | 116 | 116 | 25× |
| dragging | 16 | 7835 / 10417 | 306 / 384 / 489 | 258 | 258 | 26× |
| dragging | 24 | 12545 / 16473 | 514 / 712 / 825 | 433 | 412 | 24× |
| dragging | 32 | 18386 / 23493 | 749 / 1018 / 1225 | 632 | 594 | 25× |
| pile | 16 | 7796 / 10628 | 292 / 334 / 440 | 246 | 246 | 27× |
| pile | 32 | 16932 / 19912 | 766 / 906 / 1288 | 635 | 568 | 22× |
| chain | 16 | 8217 / 10520 | 306 / 373 / 419 | 255 | 253 | 27× |
| chain | 32 | 18000 / 23058 | 670 / 835 / 1076 | 564 | 533 | 27× |

All 20 cases, P99 and worst ticks: `SESSION-011-data/`.

- Whole-step speed-up across all 20 cases: **22× to 28×**; solver only: 27× to 34×.
- Copying state costs 15-130 µs, about 14-26% of the Rust step.
- The editor binary (debug engine, debug library, one repeat) gave similar Rust times (16 settled 293 µs, 32 dragging 744 µs).
- Repeat spread of the means: median 1.3% standalone and 4.5% in the export; largest 12.5% (32 jellies dragged, standalone) and 41% (4 jellies dragged in the export, a tick of about 70 µs).

### 6.3 Where the solver spends time, standalone, instrumented run [M]
Instrumented totals include clock reads and are higher than 6.2.

| Phase (share of the measured phases) | 16 settled | 32 settled | 32 dragging |
|---|---:|---:|---:|
| edges (includes one `pow` per body per iteration) | 55% | 46% | 44% |
| area | 14% | 13% | 11% |
| penetration recovery | 10% | 16% | 23% |
| pair pass | 8% | 12% | 8% |
| bending + shape | 7% | 6% | 6% |
| everything else | 7% | 7% | 7% |

### 6.4 Other results
| Check | Result |
|---|---|
| Same final state hash on GDScript, Rust in the export, and standalone, 20 cases | PASS [V] |
| Heap allocations while stepping (standalone, all 60 runs) | PASS [V], 0 |
| Particle, constraint and contact buffers | [M] 17 KB (4 jellies), 33 KB (16), 54 KB (32) |
| Soak: 600 s, 1,070,000 ticks (5.0 simulated hours), random drags, throws, spawns and removals up to 32 jellies | PASS [V]: no non-finite rebuild, no body left the arena, at most 4 particles inside another jelly at a checkpoint, 0 after 20 s of rest, live heap 129-135 KB throughout |
| Soak tick time | [M] mean of the window means 565 µs, steady after the first window; worst single tick 9.1 ms (cause not examined) |
| Staged tree alone: Rust tests and the documented `cargo run` commands | PASS [V], 58/58. The first attempt failed: the crate has two binaries and had no `default-run`; added |
| Memory of the whole game process, and allocations on the Godot side | NOT MEASURED |
| Struct-of-arrays against array-of-structs | NOT MEASURED; the port keeps array-of-structs |

## 7. Issues and Limitations
- Desktop only. The phone has a different CPU, compiler target and a frequency cap.
- The Godot-side copy creates new packed arrays each tick; its allocator cost is inside the "step" time but not measured separately.
- **My import created junk files:** Godot treated the benchmark CSVs as translation tables. The 26 generated files were removed and `docs/.gdignore` added.
- **New files in the working tree not made by this checkpoint's design:** earlier `--import` runs also created `.uid` files for the five untracked SESSION-004/005 test scripts. They overwrote nothing and are left uncommitted.

### Baseline re-verification (owner request, 2026-12-01)
Branch point `main` / `6aba44a`; 7 modified, 0 staged, 48 untracked before the branch. 54 of the 55 files matched their original SHA-256; the 55th, `soft-body-architecture.md`, matched exactly once this migration's added section was removed from a copy, and none of its earlier text was committed.

## 8. Git Checkpoint
Files: `rust/jelly_physics_bench/src/{lib,main,scenario}.rs`, `tests/benchmark_backends.{gd,gd.uid,tscn}`, `docs/.gdignore`, this report and `SESSION-011-data/`.

## 9. Next Steps
Checkpoint 6: Android. The owner approved installing NDK 29.0.14206865 and the Rust Android target.

## 10. Session Summary
On this desktop the Rust backend makes a physics tick 22 to 28 times faster than GDScript in a release export, including the cost of copying state, with identical final state. A five-simulated-hour soak found no instability or memory growth. Phone performance is not yet measured.
