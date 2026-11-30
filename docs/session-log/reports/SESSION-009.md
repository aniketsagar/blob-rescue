# SESSION-009: Rust migration, checkpoint 3 (GDExtension)

## 1. Session Metadata
- Session: 009
- Date: 2026-11-30
- Objective: load the Rust core into Godot 4.7.2 through a thin adapter.
- Starting branch / commit: `feature/rust-physics-engine` / `0756a63`
- Ending commit: the commit containing this report (`feat(physics): integrate Rust physics through GDExtension`)

## 2. Objective and Scope
- Intended outcome: class `JellyPhysicsWorld` with batched calls and lifecycle tests.
- Acceptance criteria: Godot loads it; worlds and bodies are created and destroyed; simulation runs; state reaches GDScript; no basic lifecycle crashes or leaks.
- Out of scope: using it in the game (checkpoint 4); Android (checkpoint 6).

## 3. Initial State
Core proven against the GDScript solver on Windows (SESSION-008).

## 4. Implementation Summary
- `rust/jelly_physics_gdextension/` (`lib.rs`, `adapter.rs`); `bin/jelly_physics.gdextension` (+ `.uid`); `rust/build.ps1`; `tests/run_native_backend_tests.gd` (+ `.uid`); `.gitignore` ignores built libraries; workspace manifest and `Cargo.lock`.
- Dependency: `godot = "=0.5.6"` with `api-4-7` (MPL-2.0). The lock file adds `godot-*`, `gdextension-api`, `glam`, `heck`, `libc`, `nanoserde`, `proc-macro2`, `quote`, `unicode-ident`, `venial`.
- Operations: create, remove, clear, rebuild, order; parameters, structure, state and bounds; step (returns rebuilt handles); positions, previous positions, masses, derived state, contacts, statistics; grab begin, target, release, configure and patch; instance count.
- Particle data crosses as whole packed arrays. Bad handles or sizes log an error, change nothing and return a failure value.

## 5. Architectural Decisions
- **D-009-1: `RefCounted` class,** so GDScript reference counting owns the native world.
- **D-009-2: copy on both directions;** the adapter never keeps a reference to a Godot array.
- **D-009-3: debug builds are optimised** (`opt-level = 2`), so the editor stays playable.
- **D-009-4: libraries are not committed;** the manifest is, and `rust/build.ps1` fills `bin/`.

## 6. Verification and Testing
| Check | Command / method | Result |
|---|---|---|
| Build debug and release | `pwsh rust/build.ps1` | PASS [V] (4.0 MB and 3.7 MB) |
| Lints | `cargo clippy --all-targets -- -D warnings` | PASS [V] |
| Fresh-clone rehearsal (committed files plus this checkpoint's, no `.godot`) | build, `--import`, tests, `--editor --quit` | PASS [V], all exit 0 |
| Extension tests | `--headless --script res://tests/run_native_backend_tests.gd` | PASS [V], 56/56. Expected error lines in the argument group |
| Same simulation through the extension | in those tests: 8 jellies, 240 ticks | PASS [V], positions and contacts identical to GDScript |
| Leaks | 4,000 world cycles, 40,000 add/removes; process working set | PASS [V], 96.2 → 96.2 MB; no live instances left |
| Release library inside Godot | | NOT RUN (the editor binary loads the debug library) |

## 7. Issues and Limitations
- **Engine crash, worked around [V].** Godot 4.7.2 segfaulted (exit 139) at the end of the **first** headless `--import` or `--editor --quit` after the extension appeared: 24 of 24 first imports, with `reloadable` on or off, never without the extension, never on later runs, and not with `--editor --quit-after 600`. The import had completed. Known upstream: godotengine/godot#123511, godot-rust/gdext#1711. `build.ps1` writes `.godot/extension_list.cfg` beforehand: 8 of 8 first imports then exit 0.
- Without a built library Godot logs a load error. Fallback behaviour is checked in checkpoint 4.
- Only the Windows library is listed in the manifest.

## 8. Git Checkpoint
Files listed in section 4 and this report.

## 9. Next Steps
Checkpoint 4: backend interface and Jelly Lab integration.

## 10. Session Summary
Godot loads the Rust solver as `JellyPhysicsWorld`; 56 checks cover simulation, state transfer, bad arguments and leaks. A first-import crash in the engine was reproduced, matched to upstream reports and avoided in the build script.
