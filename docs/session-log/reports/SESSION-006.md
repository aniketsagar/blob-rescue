# SESSION-006: Rust migration, checkpoint 0 (baseline and plan)

## 1. Session Metadata
- Session: 006
- Date: 2026-11-30
- Objective: inspect the project and toolchains, record a baseline, write the migration plan.
- Starting branch / commit: `main` / `6aba44a`
- Ending commit: the commit containing this report, on `feature/rust-physics-engine` (message `docs: define Rust physics migration plan`)

## 2. Objective and Scope
- Intended outcome: checkpoint 0 of the owner's migration brief.
- Acceptance criteria: plan matches the source; baseline recorded; existing work preserved.
- Explicitly out of scope: any change to physics, gameplay or rendering code.
- Approval: the owner's migration brief approves native code, a Rust Godot binding, checkpoint commits and pushing the feature branch.

## 3. Initial State [V]
- `main` at `6aba44a`; remote `main` at the same commit (`git ls-remote`, SSH).
- Uncommitted SESSION-004/005 work and audit documents: 7 modified, 48 untracked, 0 staged. The 48th untracked file against the handover's 47 is the migration brief `rust-migration.md`.
- Godot 4.7.2.stable.official; export templates 4.7.2 installed (Android, Windows, Web, iOS).
- rustc and cargo 1.95.0, only `x86_64-pc-windows-msvc`; clippy and rustfmt present; Visual Studio 2022.
- JDK Temurin 17.0.20.1; Android SDK `E:\Android\Sdk` with `android-35`, build-tools 35.0.1.
- **Missing:** Android NDK, `aarch64-linux-android` target, cargo-ndk, Emscripten. No phone connected.
- The session runs in native Windows, not WSL as the brief states.

## 4. Implementation Summary
- Added `docs/architecture/RUST-PHYSICS-MIGRATION-PLAN.md` and this report. No code changed in this checkpoint.
- Branch `feature/rust-physics-engine` created from `6aba44a`. The uncommitted work stays in the working tree and is excluded from migration commits. SHA-256 checksums of all 55 modified and untracked files were saved for a later comparison.

## 5. Architectural Decisions
Recorded in the plan: `SoftBody2D` stays the shared state and a backend advances it (D-006-1); the reference solver's numeric types are mirrored to aim for bit identity (D-006-2); parity tolerances fixed before measuring (D-006-3); array-of-structs layout for the port (D-006-4); the world defaults to GDScript and the Jelly Lab scene opts into Rust (D-006-5).

## 6. Verification and Testing
Desktop (Windows 11, RTX 3070), working tree including the uncommitted SESSION-005 renderer. Physics code is identical to `6aba44a`.

| Check | Command / method | Result | Evidence |
|---|---|---|---|
| Behaviour tests | `--headless --script res://tests/run_tests.gd` | PASS [V] 43/43 | terminal |
| Redraw invalidation | `run_render_invalidation_tests.gd` | PASS [V] 108 checks | terminal |
| Collision suite, full | `run_collision_tests.gd` | PASS [V], 501.2 s; native polygon test 22 false positives, 0 false negatives | terminal |
| Main scene headless | `--quit-after 300` | PASS [V], no errors | terminal |
| Physics profile | `profile_physics.gd` | [M] whole tick, settled / dragging, ms: 2: 0.82 / 0.86; 6: 2.85 / 2.92; 10: 5.40 / 4.94; 12: 6.51 / 6.82; 16: 9.10 / 8.75 | terminal |
| Pixel comparison, phone checks | | NOT RUN | |

## 7. Issues and Limitations
- **Corrections to earlier documents:** `parameters-reference.md` states the floor is at y = 774. `Rect2(14, -4000, 452, 4778)` puts it at y = 778 [V, source].
- Inconsistencies in the brief, recorded for the owner: WSL is not used; the 16-jelly target of 4 ms exceeds the 3.7 ms the profiling report allows on a capped phone with today's renderer [R]; the brief has no native speed benchmark before the full port, which the profiling report had recommended.

## 8. Git Checkpoint
- Branch `feature/rust-physics-engine`. Files in this commit: the plan and this report.

## 9. Next Steps
Checkpoint 1: standalone Rust physics core. Android toolchain installation needs the owner's agreement before checkpoint 6.

## 10. Session Summary
The environment and source were inspected, the baseline passes on desktop, and the migration plan is written with parity tolerances fixed in advance. No code changed. Android builds are blocked on a missing NDK and Rust target.
