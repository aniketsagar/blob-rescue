# The Rust physics engine

**Written:** checkpoint 8, 2026-12-01. Describes branch `feature/rust-physics-engine`. Evidence: **[V]** verified in this migration · **[M]** measured · **[R]** reported by external documentation, not tried · **[A]** assumption · **[U]** unknown.

**Status in one line:** complete and verified on Windows; built but **never run** on Android; not built for iOS, macOS, Linux or Web.

Companions: [migration plan](RUST-PHYSICS-MIGRATION-PLAN.md) · [parity](RUST-PHYSICS-PARITY.md) · [Android toolchain](ANDROID-TOOLCHAIN.md) · [manual checklist](../MANUAL-TEST-CHECKLIST.md) · [solver algorithms](soft-body-architecture.md).

## 1. Architecture

```
JellyLab / JellyController / DebugPanel          JellyRenderer / PhysicsDebugDraw
        │ commands, parameter edits                        ▲ read
        ▼                                                  │
SoftBodyWorld ── state: SoftBody2D[], SoftBodyParams, GrabConstraint, ContactBuffer
        │ step(world, dt)
        ├── GDScriptPhysicsBackend     reference solver (scripts/physics/)
        └── RustPhysicsBackend         copy state in, step, copy results out
                 │ GDExtension
            JellyPhysicsWorld          rust/jelly_physics_gdextension  (thin adapter)
                 │
            jelly_physics::World       rust/jelly_physics              (no Godot dependency)
```

Gameplay, rendering and UI do not know which backend runs. The only visible difference is its name in the HUD.

## 2. Workspace

| Crate | Kind | Dependencies |
|---|---|---|
| `jelly_physics` | library: the solver (`#![forbid(unsafe_code)]`) | none |
| `jelly_physics_gdextension` | `cdylib` exposing `JellyPhysicsWorld` | `jelly_physics`, `godot = "=0.5.6"` (`api-4-7`, MPL-2.0) |
| `jelly_physics_bench` | binaries `jelly_physics_bench` (default) and `parity` | `jelly_physics` |

`Cargo.lock` is committed. Profiles: release uses fat LTO and one codegen unit; **debug is also optimised** (`opt-level = 2`) because the editor loads it. No fast-math or `target-cpu` flags, which would break determinism. `bin/jelly_physics.gdextension` is committed; built libraries are ignored by git.

## 3. Core modules (`rust/jelly_physics/src`)

| Module | Content | GDScript counterpart |
|---|---|---|
| `math` | `Vec2`, `Rect2`, `minf`/`maxf`/`clampf` with Godot's semantics | engine |
| `params` | material parameters | `soft_body_params.gd` |
| `body` | particle state and rest structure, build, derived state | `soft_body_2d.gd` |
| `integrator` | damped position Verlet | `verlet_integrator.gd` |
| `constraints/` | edges and bending, area, shape matching, stiffness conversion | `*_constraint.gd`, `constraint_solver.gd` |
| `boundary` | walls and floor | `collision_solver.gd` |
| `collision/` | particle pairs, edge skin, recovery, the engine's polygon test | `collision_solver.gd` |
| `grab` | pointer constraint with per-substep limit | `grab_constraint.gd` |
| `world` | bodies, solve order, step schedule, non-finite safety net | `soft_body_world.gd` |
| `probe` | optional per-phase timing, free when unused | |
| `metrics` | interpenetration measurements for tests | `tests/collision_metrics.gd` |

## 4. Data structures

Per body: `Vec<Vec2>` positions, previous positions, rest offsets and area gradients; `Vec<f32>` inverse masses and rest lengths. Ring constraints are implicit pairs `(i, i+1)` and `(i, i+2)`. The world holds bodies in solve order with stable handles, a 512-point contact buffer and a 256-entry edge-skin buffer. A step allocates nothing [V]. Buffers total 54 KB at 32 jellies [M].

Array-of-structs was kept from the reference; struct-of-arrays was not measured [U].

**Numeric rule:** vectors are 32-bit and scalar maths 64-bit, narrowing exactly where GDScript does. Changing this breaks parity.

## 5. Execution flow

Per 60 Hz tick `RustPhysicsBackend.step`:
1. send world settings; remove natively any body that left; for each body send parameters, structure (only if `build_revision` changed) and state; send the solve order if it changed; send the grab;
2. `JellyPhysicsWorld.step(dt)` runs the schedule: 4 substeps of integrate → boundary response → bending and shape → 6 × (edges, area, grab, projection) → contacts (pairs, edge skin, up to 2 recovery rounds) → projection; then the finite check and derived state;
3. copy back positions, previous positions, centroid, rotation, bounds and contacts; for any body the core reports as non-finite call `SoftBodyWorld.recover_body`.

## 6. Public API

### 6.1 Rust core

`World::new(WorldConfig)`, `add_body`, `remove_body`, `clear`, `set_order`, `body`/`body_mut`/`bodies`, `grab_begin`, `grab_mut`, `step`, `step_probed`, `contacts`, `rebuilt`, `stats`. `Body::new`, `from_parts`, `build`, `set_structure`, `set_state` and accessors. Single solver functions are public for tests and parity.

### 6.2 Godot class `JellyPhysicsWorld`

| Group | Methods |
|---|---|
| Bodies | `add_body(params, center) -> handle`, `remove_body`, `clear`, `body_count`, `has_body`, `rebuild_body`, `set_params`, `set_structure`, `set_state`, `set_order` |
| Readback | `positions`, `prev_positions`, `inv_masses`, `particle_radius`, `derived`, `contacts` |
| World | `set_config`, `set_bounds`, `step(dt) -> rebuilt handles`, `last_step_usec`, `stats` |
| Grab | `grab_begin`, `grab_set_target`, `grab_release`, `grab_configure`, `grab_set_patch`, `grab_active` |
| Info | `live_instances()`, `core_version()` |

`params` is a `PackedFloat64Array` of the 11 `SoftBodyParams` values in declaration order. Bad handles or sizes log an error, change nothing and return `false`, `-1` or an empty array.

## 7. Backend selection

Highest priority first:

| Route | Example |
|---|---|
| code | `world.use_backend(GDScriptPhysicsBackend.new())` |
| command line | `-- physics=gdscript` (or `rust`, `auto`) |
| project setting | `jellypop/physics/backend = "gdscript"` |
| property | `World.backend` in `jelly_lab.tscn` (set to `AUTO`) |

A bare `SoftBodyWorld` defaults to GDScript. `RUST` and `AUTO` fall back to GDScript with a warning when the library is missing. Android builds cannot take command-line arguments: use the project setting.

## 8. Build, test and export

Needs Rust 1.94 or later (built with 1.95.0), Visual Studio C++ tools, Godot 4.7.2.

```powershell
pwsh rust/build.ps1                                  # Windows debug and release into bin/
$G = "E:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"
& $G --headless --path . --import

cargo test --manifest-path rust/Cargo.toml                                   # core, 58 tests
& $G --headless --path . --script res://tests/run_native_backend_tests.gd    # extension
& $G --headless --path . --script res://tests/run_backend_tests.gd           # backends in the lab
pwsh tests/parity/run_parity.ps1                                             # GDScript vs Rust, ~8 min
& $G --headless --path . --script res://tests/run_collision_tests.gd -- physics=rust
cargo run --release --manifest-path rust/Cargo.toml -p jelly_physics_bench   # benchmarks
pwsh tests/export_windows.ps1 -OutDir <empty folder>                         # Windows release

# Android (see ANDROID-TOOLCHAIN.md)
pwsh rust/build.ps1 -Android -NdkHome E:\Android\Sdk\ndk\29.0.14206865
pwsh tests/android/export_apk.ps1 -Kind game -OutDir <empty folder>          # test APKs, debug-signed
pwsh tests/android/run_on_device.ps1 -Mode native -OutDir <folder>           # needs a phone
```

**Release signing and store publishing are not set up.** The repository's `export_presets.cfg` is not committed. An Android export of the repository needs `textures/vram_compression/import_etc2_astc=true` in `project.godot`; at the time of writing that line is an uncommitted local change, so `export_apk.ps1` adds it to its copy.

**Changing the solver:** change both implementations, then run parity, the backend tests and the collision suite on both backends.

## 9. Platform compatibility

| Platform | Built | Runs | Notes |
|---|---|---|---|
| Windows x86-64 | yes [V] | yes [V] | editor and release export |
| Android arm64 | yes [V] | **not verified** | API 24+, 16 KB aligned; device tests pending |
| Android 32-bit, x86 | no | | not listed in the manifest |
| Web | no native library | GDScript fallback runs [V] | see below |
| iOS arm64 | no | [U] | needs a Mac; see below |
| macOS, Linux | no | [U] | not attempted; manifest has no entry, so GDScript would be used [A] |

### 9.1 Web

- **Verified** (headless Edge 158, local server, three export variants): the game starts and runs the GDScript backend.
- With the manifest included, export warns `No "wasm32" library found` and the page logs three load errors before falling back. **Excluding `bin/*` in the Web preset** gives a clean export and only the fallback warning.
- Web performance was not measured.
- A native Web build is not attempted. The binding documents it as experimental [R]: nightly Rust with `-Zbuild-std`, target `wasm32-unknown-emscripten`, features `api-custom` and `experimental-wasm`, an export with "Extensions Support", and separate threaded and single-threaded builds. It recommends Emscripten 3.1.74, while Godot 4.7.2's templates report **Emscripten 4.0.20** [V], so version compatibility must be settled first. Neither nightly nor Emscripten is installed here.

### 9.2 iOS

Not buildable on Windows. According to the binding's guide [R]: a Mac with Xcode, `rustup target add aarch64-apple-ios`, `cargo build --release --target aarch64-apple-ios`, wrap the `.dylib` in a `.framework` with an `Info.plist`, add `ios.release` to the manifest, then sign with the app. Support is described as experimental. Until then an iOS export would be expected to log the load error and use GDScript [A].

## 10. Performance

Desktop only: Ryzen 7 5700G, Windows release export, median of three, µs per tick [M]. Details: `SESSION-011.md`.

| Jellies | Settled GDScript → Rust | Dragging GDScript → Rust |
|---:|---|---|
| 4 | 1496 → 65 | 1783 → 70 |
| 8 | 3683 → 147 | 3573 → 144 |
| 16 | 7899 → 290 | 7835 → 306 |
| 24 | 12646 → 498 | 12545 → 514 |
| 32 | 17685 → 626 | 18386 → 749 |

22-28× for the whole step, including 14-26% spent copying state; 27-34× inside the solver.

**Phone speed is unknown [U].** The targets (16 and 24 jellies ≤ 4 ms, 32 ≤ 6 ms on the M52) are untested. Scaling the desktop factor onto earlier phone figures would be a guess, not a result. Rendering is unchanged and was the other limit at 24 and 32 jellies [R].

## 11. Known limitations

- Nothing has run on a phone; no person has playtested either backend.
- Parity is exact for particle state on Windows only; `rotation` differs by up to 4.4e-16 rad between the maths libraries. ARM64 parity is unverified.
- Every tick copies all state each way and allocates new packed arrays on the Godot side.
- A grab on a body outside the world is ignored by the Rust backend.
- Inherited from the reference and deliberately unchanged:
  - one NaN particle can spread to other jellies, which are then all rebuilt on one spot;
  - rebuilding jellies while paused can leave them overlapping a wall until the next step;
  - iteration stiffness, contact order and stale bounds within a contact pass behave as before.
- A fresh clone without built libraries logs one load error at start.
- In long runs the engine's object count rose in a few one-off steps on both backends (about 48 objects over 40 scene loads, memory level). Not identified.
- A jelly seen tangled after a scripted drag during the earlier profiling has not been investigated [R].
- The first headless `--import` after the extension appears crashes Godot 4.7.2 at exit unless `.godot/extension_list.cfg` already lists it; `rust/build.ps1` writes it.

## 12. Debugging

| Symptom | Look at |
|---|---|
| HUD says `(gdscript)` | library not built or not loaded: run `rust/build.ps1`; check for "dynamic library not found" |
| Copying the DLL fails | close the editor |
| Segfault after a first import | see section 11; run `rust/build.ps1`, import again |
| Behaviour differs between backends | `run_parity.ps1` reports the first differing tick, body and value |
| Slow in the editor | the editor uses the debug library; time a release export |
| Where does the time go | `jelly_physics_bench --phases` |
| Android crash or load failure | `adb logcat`, search for `godot` and `jelly_physics` |

## 13. Rollback

Each was verified [V] (routes 1-4 in SESSION-010 and SESSION-013, route 5 in SESSION-014):

1. `-- physics=gdscript` at start.
2. Project setting `jellypop/physics/backend = "gdscript"`.
3. In `jelly_lab.tscn`, set `World.backend` to GDScript.
4. Delete `bin/jelly_physics.gdextension` and the libraries; or delete only the library.
5. Git: `main` does not contain the migration.

## 14. Later optimisations (not part of the migration)

Sleeping and wake-up, simulation islands, broad phase, adaptive iterations, separate collision geometry, render interpolation, SIMD, threads, memory layout, and a cheaper state copy. Measure on the phone first.
