# CLAUDE.md: Blob Rescue

Blob Rescue is a casual physics game prototype built in **Godot 4.7.2, GDScript**, targeting Android, iOS, Web and Windows. The main scene is **Blob Rescue** (`scenes/main/blob_rescue.tscn`): shoot explosive jellies to blast openings in a big translucent blob and rescue the baby jellies inside without hitting them; see `docs/architecture/BLOB-RESCUE-PROTOTYPE.md`. It runs on a custom 2D soft-body physics engine (Verlet + PBD-style constraints).

`BlobRescueGame` extends `JellyPopGame`: this repository carries a **frozen copy of the JellyPop game base** (launcher, aiming, input, world stepping, restart, and the merge-game classes it loads: config, tiers, merge rules, combo, Jelly Grip, save data, wall adhesion, `GameSfx`), taken at the repository split. Blob Rescue turns the merge features off through the base class's hooks. The copy is not synced with JellyPop; decoupling it is a separate, approved increment, not part of the split.

User-facing instructions: `README.md`. Current project state: `docs/session-log/BASELINE-STATUS.md`. Physics snapshot record: `PHYSICS_VERSION.md`.

The original soft-body-exp repository at commit 3609629 is the historical source for reports and documents not included here.

**Physics backends:** the solver exists twice, as the GDScript reference (`scripts/physics/`) and as a Rust port (`rust/`, GDExtension) that the game uses when its library is built. This repository carries a **frozen snapshot**; the canonical physics is the **Jelly Physics Sandbox** repository. Read `docs/architecture/RUST-PHYSICS-ENGINE.md` before touching anything physics-related.

## Environment

- Godot editor: `E:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe`. Note that `E:\Godot_v4.7.2-stable_win64.exe` is a **directory**.
- Console build, for CLI and tests: `E:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe`
- Platform: Windows 11. Bash (Git Bash) and PowerShell are both available.
- Rust 1.94 or later for the native physics library. Android builds also need NDK r29 and the `aarch64-linux-android` target (`docs/architecture/ANDROID-TOOLCHAIN.md`).

## Key commands

```bash
G="/e/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe"
pwsh rust/build.ps1                                                 # native library into bin/ (build before using the Rust backend)
"$G" --headless --path . --import                                   # register classes / import assets
"$G" --headless --path . --editor --quit                            # editor load check
"$G" --path .                                                       # run Blob Rescue
"$G" --headless --path . --script res://tests/run_blob_tests.gd     # Blob Rescue, exit 0/1 (-- physics=gdscript|rust)
"$G" --path . --script res://tests/run_blob_audio_check.gd -- <out_dir>   # windowed audio check, needs an audio device; run under timeout
"$G" --headless --path . --script res://tests/run_native_backend_tests.gd    # native extension smoke test, exit 0/1
cargo test --manifest-path rust/Cargo.toml                          # Rust core tests (snapshot)
pwsh tests/android/export_apk.ps1 -OutDir <empty folder>            # Android test APKs (com.jellypop.blobrescue), debug-signed (last commit; -WorkingTree for uncommitted changes)
pwsh tests/export_windows.ps1 -OutDir <empty folder>                # Windows release build
```

Parity, benchmarks, the collision and backend suites, render tests and profiling live in the Jelly Physics Sandbox repository.

## Code conventions

- Typed GDScript, one responsibility per script, `class_name` for reusable classes.
- `scripts/physics/` holds no rendering code; `scripts/rendering/` never writes physics state.
- Physics hot loops are allocation-free. They alias packed arrays into locals (`var pos := body.positions`), which in Godot 4.7.2 share storage with the body (see the note in `scripts/physics/soft_body_2d.gd`).
- Approved native code: the Rust workspace in `rust/` (core without dependencies; the adapter uses the pinned `godot` crate). No other GDExtension, C++ or third-party dependency unless explicitly approved.

## Physics snapshot rule

- **Do not edit** `scripts/physics/`, `rust/` or `bin/jelly_physics.gdextension` in this repository. Physics changes are implemented and validated in Jelly Physics Sandbox first.
- Synchronising a new snapshot into this repository requires the owner's explicit approval. Copy whole directories, then update `PHYSICS_VERSION.md` and run the Blob Rescue suite on both backends, the native smoke test and `cargo test`.
- Gameplay code that uses the physics (`BlobField`, the static row bodies, explosions) is game code and belongs here.

## Development Session Management

These rules apply to **every** Claude Code session in this repository.

### At session start
1. Read this file, `docs/session-log/HANDOVER.md` (if present), `docs/session-log/README.md`, `docs/session-log/BASELINE-STATUS.md` and the latest report in `docs/session-log/reports/`.
2. Run `git status` and `git log --oneline -5`.
3. Give the user a short context summary: current state, latest completed milestone, outstanding work, known blockers, and the immediate next step.
4. Do not start a new feature until its scope has been discussed and approved.

### Workflow
Follow **INSPECT → PLAN → APPROVE → IMPLEMENT → TEST → REVIEW → CHECKPOINT**, as described in `docs/AI-ASSISTED-DEVELOPMENT-AND-VERIFICATION.md`. Present a plan and wait for approval before substantial work. Implement only the approved scope; avoid unrelated refactors.

### Evidence rules
- Classify claims as **[V] verified current**, **[R] reported earlier** or **[A] assumption / unverified**. Never present [R] or [A] as [V].
- A [V] claim cites its evidence: a command and its output, a test name, a file and function, or a screenshot.
- Record actual test results only. Mark each check as PASS, FAIL, NOT RUN or PARTIAL. A script existing is not proof that its feature works.
- Do not blindly trust earlier summaries; re-inspect the code when it matters.

### At session end (substantial work)
1. Write the next sequential report, `docs/session-log/reports/SESSION-NNN.md`, using the template in `docs/session-log/README.md`.
2. Update `docs/session-log/BASELINE-STATUS.md`. Keep it concise and current, not a history.
3. When the owner is pausing work, replace `docs/session-log/HANDOVER.md` with a short "pick up here" note.
4. Update `docs/architecture/` if the architecture changed, and `README.md` if user-facing instructions changed.
5. Record `git status` and the next development increment.

### Integrity
- Session reports are **append-only history**. Never edit an old report to change what happened. Make corrections in a new report, or in a clearly dated "Correction" note appended to the old one.
- Keep documentation synchronized with the code; documentation describes actual code, not intended architecture.
- Do not commit unless the user explicitly asks.
- Small maintenance tasks don't need a full report, but meaningful changes must still be reflected in BASELINE-STATUS.md or the next report.
