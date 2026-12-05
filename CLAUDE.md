# CLAUDE.md: JellyPop

JellyPop is a casual physics-based jelly merging game built in **Godot 4.7.2, GDScript**, targeting Android, iOS, Web and Windows. The main scene is the **JellyPop MVP** (`scenes/main/jellypop_game.tscn`: shoot jellies up from a launcher, merge equal tiers, combos, Jelly Grip; see `docs/architecture/JELLYPOP-MVP.md`). It is built on the **Jelly Lab** (`scenes/main/jelly_lab.tscn`), a custom 2D soft-body physics playground (Verlet + PBD-style constraints).

User-facing instructions: `README.md`. Current project state: `docs/session-log/BASELINE-STATUS.md`.

**Physics backends:** the solver exists twice, as the GDScript reference (`scripts/physics/`) and as a Rust port (`rust/`, GDExtension) that the game and the Jelly Lab use when its library is built. Read `docs/architecture/RUST-PHYSICS-ENGINE.md` before changing physics.

## Environment

- Godot editor: `E:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe`. Note that `E:\Godot_v4.7.2-stable_win64.exe` is a **directory**.
- Console build, for CLI and tests: `E:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe`
- Platform: Windows 11. Bash (Git Bash) and PowerShell are both available.
- Rust 1.94 or later for the native physics library. Android builds also need NDK r29 and the `aarch64-linux-android` target (`docs/architecture/ANDROID-TOOLCHAIN.md`).

## Key commands

```bash
G="/e/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe"
"$G" --headless --path . --import                                   # register classes / import assets
"$G" --headless --path . --editor --quit                            # editor load check
"$G" --headless --path . --quit-after 300                           # run main scene headless
"$G" --headless --path . --script res://tests/run_tests.gd          # behavioural tests (lab), exit 0/1
"$G" --headless --path . --script res://tests/run_game_tests.gd     # JellyPop game loop, exit 0/1 (-- physics=gdscript|rust)
"$G" --path . res://scenes/main/jelly_lab.tscn                      # run the Jelly Lab instead of the game
"$G" --headless --path . --script res://tests/run_render_invalidation_tests.gd   # redraw invalidation, exit 0/1
"$G" --path . --fixed-fps 60 --script res://tests/run_render_pixel_tests.gd -- <out_dir>  # windowed pixel comparison (needs GPU)
"$G" --path . --script res://tests/capture_screens.gd -- <out_dir>  # windowed screenshots (needs GPU)
"$G" --headless --path . --script res://tests/tune_sweep.gd         # material feel metrics
"$G" --headless --path . --script res://tests/profile_physics.gd    # per-component physics cost
pwsh rust/build.ps1                                                 # native library into bin/ (build before using the Rust backend)
cargo test --manifest-path rust/Cargo.toml                          # Rust core tests
"$G" --headless --path . --script res://tests/run_native_backend_tests.gd    # extension, exit 0/1
"$G" --headless --path . --script res://tests/run_backend_tests.gd           # both backends in the lab, exit 0/1
"$G" --headless --path . --script res://tests/run_collision_tests.gd -- physics=rust   # or physics=gdscript
pwsh tests/parity/run_parity.ps1                                    # GDScript vs Rust, about 10 min (-Quick about 2 min)
cargo run --release --manifest-path rust/Cargo.toml -p jelly_physics_bench   # standalone benchmark
pwsh tests/android/export_apk.ps1 -Kind game|blob -OutDir <empty folder>     # Android test APKs (blob = Blob Rescue, own package), debug-signed (last commit; -WorkingTree for uncommitted changes)
pwsh tests/android/run_on_device.ps1 -Mode native|app ...                     # phone tests: unlocked phone, USB; sets stay-awake and restores it (see SESSION-012 §6.6, SESSION-015)
```

## Code conventions

- Typed GDScript, one responsibility per script, `class_name` for reusable classes.
- `scripts/physics/` holds no rendering code; `scripts/rendering/` never writes physics state.
- Physics hot loops are allocation-free. They alias packed arrays into locals (`var pos := body.positions`), which in Godot 4.7.2 share storage with the body (see the note in `scripts/physics/soft_body_2d.gd`).
- Document non-obvious physics maths in the doc comment of the class that implements it.
- Approved native code: the Rust workspace in `rust/` (core without dependencies; the adapter uses the pinned `godot` crate). No other GDExtension, C++ or third-party dependency unless explicitly approved.
- A solver change goes into **both** implementations, keeps the Rust numeric rules (32-bit vectors, 64-bit scalars, same order), and is checked with parity, the backend tests and the collision suite on both backends.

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
