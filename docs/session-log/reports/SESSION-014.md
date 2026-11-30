# SESSION-014: Rust migration, checkpoint 8 (platforms, handover, final report)

## 1. Session Metadata
- Session: 014
- Date: 2026-12-01
- Objective: platform compatibility, documentation, final verification and report.
- Starting branch / commit: `feature/rust-physics-engine` / `34213cb`
- Ending commit: the commit containing this report (`docs: complete Rust physics engine migration documentation`)

## 2. Objective and Scope
Checkpoint 8. No code change.

## 3. Initial State
Checkpoints 0-7 committed and pushed.

## 4. Implementation Summary
- New: `docs/architecture/RUST-PHYSICS-ENGINE.md`; this report and `SESSION-014-data/`.
- Updated: `CLAUDE.md`, `README.md`, `BASELINE-STATUS.md`, `HANDOVER.md`, session-log `README.md`, `RUST-PHYSICS-PARITY.md`.
- `CLAUDE.md`, `README.md` and `BASELINE-STATUS.md` held uncommitted earlier edits: only this migration's additions were committed; the earlier edits remain uncommitted, verified unchanged against the saved initial diff.
- The previous handover (uncommitted, about the profiling) was copied byte for byte to `docs/session-log/HANDOVER-before-rust-migration.md`, left untracked, before `HANDOVER.md` was replaced.

## 5. Architectural Decisions
- **D-014-1: committed versions of shared documents are built from HEAD plus this migration's additions,** so unrelated work is never committed.

## 6. Verification and Testing

### 6.1 Fresh clone of the final code (`34213cb`), built from nothing [V]
`SESSION-014-data/fresh_clone_verification.txt`.

| Check | Result |
|---|---|
| `rust/build.ps1` | PASS, 413 s |
| `cargo test --release` / clippy / fmt | PASS, 58/58 / PASS / PASS |
| First `--import`; editor load | PASS; PASS, no errors |
| Behaviour tests on Rust and on GDScript | PASS, PASS |
| Extension tests; backend tests | PASS 57/57; PASS 31/31 |
| Collision suite, full, both backends | PASS; 167 verdict and metric lines identical, 95 passes each |
| Main scene | PASS, Rust |
| Parity, full, with negative control | PASS: 79 scenarios, 64,450 ticks, particle state bit-identical, largest difference 4.4e-16 (`rotation`); control detected |
| `main` alone (`6aba44a`): import and behaviour tests | PASS |

### 6.2 Platforms
| Target | Build | Run | Evidence |
|---|---|---|---|
| Windows x86-64 | PASS | PASS | 6.1, SESSION-013 |
| Android arm64 | PASS (static checks) | **PENDING** | SESSION-012, SESSION-013 |
| Web, GDScript | export PASS | PASS in headless Edge 158, three variants | `web_fallback.txt` |
| Web, native | NOT BUILT | | needs nightly Rust and Emscripten; template reports Emscripten 4.0.20, binding guide recommends 3.1.74 [R] |
| iOS | NOT BUILT | | needs a Mac and Xcode [R] |
| macOS, Linux | NOT ATTEMPTED | | |

Binding documentation was read from the `godot-rust/book` repository on 2026-12-01. A Web export that includes the manifest warns and logs load errors before falling back; excluding `bin/*` avoids both.

## 7. Issues and Limitations
- Committed documents (the plan, the engine document, several reports) refer to the audit, verification, profiling, SESSION-004 and SESSION-005 documents, which are untracked and so absent from a clone.
- Otherwise see the final report below.

## 8. Git Checkpoint
Documentation only. Uncommitted work remaining in the tree is the pre-existing SESSION-004/005 work and its documents, five `.uid` files generated for those test scripts by this migration's imports, and the handover backup.

## 9. Next Steps
Device tests (SESSION-012 §6.6), the manual checklist, then the owner's merge decision.

## 10. Session Summary
The platform picture and documentation are complete, and the final code passes everything from a fresh clone on Windows. Android has been built but never run.

---

# Final report

## F1. Architecture
`SoftBodyWorld` keeps the state and delegates each tick to a backend: the GDScript reference, or Rust through the GDExtension class `JellyPhysicsWorld`. Gameplay, rendering and UI are unaware of the choice. See `RUST-PHYSICS-ENGINE.md` §1.

## F2. Rust workspace
`rust/jelly_physics` (solver, no dependencies), `rust/jelly_physics_gdextension` (adapter, `godot` 0.5.6), `rust/jelly_physics_bench` (benchmark and parity binaries).

## F3. Algorithms migrated
Vector maths with Godot's semantics, body construction, damped Verlet, boundary response and projection, bending, shape matching, edges, area, grab with limiter, particle contacts, edge skin, penetration recovery with the engine's polygon test, collision scheduling, the world step and non-finite recovery. No algorithm, order or parameter was changed.

## F4. Parity
Windows x86-64: particle positions, velocities, bounds, centroids and contacts bit-identical in 79 scenarios and in every solver function alone. `rotation` differs by at most 4.4e-16 rad and zero-valued rest offsets by 4.8e-19 px (different maths libraries). ARM64 not compared.

## F5. Tests
58 Rust, 57 extension, 31 backend checks; behaviour and collision suites on both backends; release soaks of 60 (Rust) and 45 (GDScript) simulated minutes. All pass.

## F6. Desktop benchmarks [M]
Release export, 16 jellies: 7.90 → 0.29 ms settled, 7.84 → 0.31 ms dragging. All 20 cases: 22-28× for the whole step, 27-34× for the solver; copying state is 14-26% of the Rust step (SESSION-011).

## F7. Android benchmarks
**None. Pending a device.**

## F8. Memory and allocations
The Rust step allocates nothing; buffers are 17 KB (4 jellies) to 54 KB (32). Standalone soak, 5 simulated hours: heap 129-135 KB throughout. Release lab soak: private memory 42.2 → 42.8 MB over 60 simulated minutes (GDScript 41.6 → 42.0 over 45). Godot-side allocation by the state copy was not measured. No Android memory data.

## F9. Platform matrix
Section 6.2.

## F10. Remaining defects
| Defect | Origin | State |
|---|---|---|
| Godot 4.7.2 crashes at the end of a first headless import that discovers an extension | engine (upstream reports) | worked around in `build.ps1` |
| One NaN particle can spread to other jellies | reference solver | reproduced by the port, not fixed |
| Rebuilding while paused can leave jellies overlapping a wall until resumed | game | not fixed |
| One-off steps in object count in long runs | unknown; both backends | not identified; memory level |
| Tangled jelly seen after a scripted drag in the earlier profiling [R] | reference solver | not investigated |

## F11. Known limitations
No phone result; no human playtest; Web, iOS, macOS and Linux without the native library; state copied in full each tick; rendering cost unchanged, so 24 and 32 jellies at 60 FPS remain doubtful on the phone [R]; physics targets untested on the phone; struct-of-arrays not measured; test APKs only, no release signing.

## F12. Checkpoint commits
| # | Commit | Message |
|---:|---|---|
| 0 | `e045e20` | docs: define Rust physics migration plan |
| 1 | `0ac60cf` | feat(physics): implement standalone Rust soft-body core |
| 2 | `0756a63` | test(physics): establish GDScript and Rust parity |
| 3 | `0598ff1` | feat(physics): integrate Rust physics through GDExtension |
| 4 | `6a67bec` | feat(game): integrate Rust physics backend into Jelly Lab |
| 5 | `fb96fe8` | perf(physics): add reproducible Rust physics benchmarks |
| 6 | `289911c` | build(android): prepare Rust physics ARM64 integration |
| 7 | `34213cb` | feat(android): integrate Rust-backed JellyPop physics (**device verification pending**) |
| 8 | this commit | docs: complete Rust physics engine migration documentation |

## F13. Branch
`feature/rust-physics-engine`, pushed to `origin`. Not merged; `main` unchanged at `6aba44a`.

## F14. Backend switching
`-- physics=gdscript|rust|auto`; project setting `jellypop/physics/backend`; `World.backend` in `jelly_lab.tscn`; `SoftBodyWorld.use_backend()`. See `RUST-PHYSICS-ENGINE.md` §7.

## F15. Android build and export
```powershell
pwsh rust/build.ps1                                  # needed by the exporting editor
pwsh rust/build.ps1 -Android -NdkHome E:\Android\Sdk\ndk\29.0.14206865
pwsh tests/android/export_apk.ps1 -Kind game -OutDir <empty folder>
```

## F16. Outstanding device-dependent tests
Library load and start-up; ARM64 parity; standalone and in-game physics speed against the targets; FPS, script and render-server time; CPU frequency limit and temperature over 10 minutes or more; memory; lifecycle, background and foreground, screen lock; touch; manual play. Commands: SESSION-012 §6.6 and `docs/MANUAL-TEST-CHECKLIST.md`.

## Acceptance criteria of the brief
| # | Criterion | State |
|---:|---|---|
| 1 | Standalone Rust core works | met |
| 2 | GDScript reference available | met |
| 3 | Parity harness passes | met (Windows) |
| 4 | GDExtension loads in Godot 4.7.2 | met (Windows) |
| 5 | Jelly Lab runs with Rust | met (Windows) |
| 6 | Existing physics regression tests pass | met |
| 7 | Windows build works | met |
| 8 | Android arm64 build works | met: builds and static checks only |
| 9 | Android device validation completed or marked pending | **marked pending** |
| 10 | Rust-versus-GDScript performance measured | met on desktop; **not on a phone** |
| 11 | Documentation complete | met |
| 12 | Own commit per successful checkpoint | met |
| 13 | Feature branch pushed | met |
| 14 | Rollback instructions verified | met |

Deviations from the brief: work ran in native Windows, not WSL; the Android toolchain was installed only after separate approval; checkpoint 7's prescribed commit message was used although Android device verification is pending.
