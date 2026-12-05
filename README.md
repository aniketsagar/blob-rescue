# Blob Rescue

A casual 2D soft-body physics game prototype in **Godot 4.7.2 / GDScript**, with the physics solver also ported to **Rust**.

**Blob Rescue** (`scenes/main/blob_rescue.tscn`, the main scene): a big translucent blob hangs in a box with baby jellies trapped inside. Shoot explosive jellies (bombs) from the launcher at the bottom to blast openings; babies fall out through them into the safe zone. A bomb that touches a baby, or a blast too close to one, fails the level; rescuing every baby wins. Design and code: `docs/architecture/BLOB-RESCUE-PROTOTYPE.md`.

The game is built on a frozen copy of the JellyPop game base (launcher, aiming, input, world stepping; `docs/architecture/JELLYPOP-MVP.md`). The physics is a frozen snapshot of the **Jelly Physics Sandbox** repository, the canonical home of the solver and its tests (see `PHYSICS_VERSION.md`).

The original soft-body-exp repository at commit 3609629 is the historical source for reports and documents not included here.

Portrait 480×854 design view, GL Compatibility renderer (targets Android, iOS, Web and Windows).

## Open and run

1. Godot 4.7.2: `E:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe`.
2. **Project Manager → Import →** select `project.godot` in this folder, then press **F5** to run Blob Rescue.
3. Build the native physics library once (`pwsh rust/build.ps1`), or the game runs on the slower GDScript solver.

Command line:

```powershell
$godot = "E:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"
& $godot --path .                                   # run Blob Rescue
& $godot --path . --editor                          # open the editor
& $godot --path . -- physics=gdscript               # force the GDScript solver (also physics=rust)
```

## How to play

| Input | Action |
|---|---|
| Press and drag in the play area (mouse or touch) | Aim; a dotted guide shows the flight path |
| Release, or Space | Shoot a bomb |
| **Music** and **SFX** buttons in the top bar | Music and sound effects on or off (on at start, not saved) |
| **Restart** in the top bar, the result panel, or R | Restart the level |
| Esc, P or Android back | Pause / resume (the pause panel has Resume and Restart) |

- A bomb explodes when it touches the blob, a baby, a wall, the floor or the ceiling, or after a 3 s fuse.
- Explosions remove blob material (health shown in the top bar) and carve permanent openings.
- A baby that falls into the safe zone at the bottom is rescued. A bomb that touches a baby, or a blast centred within 14 px of a baby's edge, kills it and the level fails.

## Project layout

```
project.godot
PHYSICS_VERSION.md           Physics snapshot record (source commit, tree hashes)
scenes/
  main/blob_rescue.tscn      Blob Rescue (main scene)
  jelly/jelly.tscn           One jelly: JellyController + JellyRenderer
sound/                       Background music track (MP3, looped by the game)
scripts/
  physics/                   Physics snapshot (do not edit here): pure simulation, no Nodes except SoftBodyWorld
  gameplay/
    blob_rescue_game.gd      BlobRescueGame (extends JellyPopGame): blob bodies, babies, bombs, explosions, win and loss
    blob_field.gd            BlobField: the blob as a damageable grid of material cells
    jelly_controller.gd      Owns one body, registers it, binds the renderer
    jellypop_game.gd, jellypop_config.gd, jellypop_level.gd, jelly_tiers.gd, merge_rules.gd,
    combo_tracker.gd, jelly_grip.gd, save_data.gd, wall_adhesion.gd   Frozen JellyPop game base
  rendering/
    blob_renderer.gd, blob.gdshader   The blob (threshold shader over the material mask)
    blob_rescue_renderer.gd  Ceiling, safe zone, blasts and labels
    jelly_renderer.gd        Smooth glossy jelly with a face
    level_renderer.gd, launcher_renderer.gd, jelly_icon.gd   Frozen game-base drawing
  audio/
    blob_sfx.gd              BlobSfx (extends GameSfx): music, five synthesised effects, limiter bus
    game_sfx.gd              Frozen game base: background music and sound effects
  ui/
    blob_hud.gd              Blob health, babies, Music and SFX toggles, Restart, result and pause panels
rust/                        Rust workspace snapshot: solver, GDExtension adapter, benchmarks
bin/                         jelly_physics.gdextension (the libraries are built, not committed)
tests/
  run_blob_tests.gd          Headless Blob Rescue tests
  run_blob_audio_check.gd    Windowed audio check
  run_native_backend_tests.gd  Native extension smoke test
  export_windows.ps1         Windows release build
  android/export_apk.ps1     Android test APKs (com.jellypop.blobrescue)
```

## Physics backends

The game runs its physics in Rust when the native library has been built, and otherwise in GDScript. The physics itself is described in `docs/architecture/soft-body-architecture.md` and `docs/architecture/RUST-PHYSICS-ENGINE.md`.

Build the library (needs Rust 1.94 or later and the Visual Studio C++ tools):

```powershell
pwsh rust/build.ps1
& $godot --headless --path . --import
```

Without it the game still works, after logging a "dynamic library not found" error at start.

To force a backend, run `& $godot --path . -- physics=gdscript` (or `rust`), or set the project setting `jellypop/physics/backend`.

- **Android:** `pwsh rust/build.ps1 -Android -NdkHome <ndk folder>`, then `pwsh tests/android/export_apk.ps1 -OutDir <empty folder>` for debug-signed test APKs (`com.jellypop.blobrescue`, installs next to JellyPop). See `docs/architecture/ANDROID-TOOLCHAIN.md`. **Not covered:** a hands-on playtest, other devices, release signing.
- **Web:** there is no native library, so GDScript runs. Exclude `bin/*` in the Web export preset to avoid load errors.
- **iOS, macOS, Linux:** the native library hasn't been built.

## Tests

```powershell
$godot = "E:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"
& $godot --headless --path . --import                                  # first time: register classes
& $godot --headless --path . --script res://tests/run_blob_tests.gd    # Blob Rescue, 74 checks, exit code 0/1 (add -- physics=gdscript or rust)
& $godot --path . --script res://tests/run_blob_audio_check.gd -- <out_dir>   # audio, windowed, needs an audio device; exit code 0/1
& $godot --headless --path . --script res://tests/run_native_backend_tests.gd   # native extension (build it first)
cargo test --manifest-path rust/Cargo.toml                             # Rust physics core (snapshot)
```

The parity, collision, backend and render suites run in the Jelly Physics Sandbox repository.

## Known limitations

- **Not played by a person yet**, on desktop or a phone; the sounds haven't been approved by ear.
- The blob never moves; the fluid look comes only from the shader, and the outline is wavy at the 16 px cell size.
- Side openings don't free babies, blasts don't push them, and bombs are the same size as babies.
- Firing while a baby falls can kill it.
- The music is a song with a fade-out ending, not a seamless loop; the wrap goes from the fade to the intro.
- On a tall phone screen the game area sits low, with a wide empty band under the top bar.

## Development documentation

- `CLAUDE.md`: environment, commands, the physics snapshot rule and the session-management rules for Claude Code.
- `PHYSICS_VERSION.md`: the physics snapshot record.
- `docs/session-log/BASELINE-STATUS.md`: the current project state. Start here.
- `docs/session-log/reports/`: per-session history (append-only). Reports SESSION-017, 018, 023 and 024 are here; the rest are in the original soft-body-exp repository.
- `docs/architecture/BLOB-RESCUE-PROTOTYPE.md`: the game's design and code.
- `docs/architecture/JELLYPOP-MVP.md`: the game base Blob Rescue is built on.
- `docs/architecture/soft-body-architecture.md`, `RUST-PHYSICS-ENGINE.md`, `RUST-PHYSICS-PARITY.md`, `RUST-PHYSICS-MIGRATION-PLAN.md`: the physics snapshot.
- `docs/AI-ASSISTED-DEVELOPMENT-AND-VERIFICATION.md`: workflow and verification standards.

## Next milestones

1. **Owner listening and playtest:** the sounds (`docs/session-log/reports/SESSION-024-data/*.wav`), then the game on desktop and the M52.
2. **Owner decisions** (SESSION-023 §9): blasts pushing babies, side openings, bomb size, the blob's look, music under the win jingle, the tall-screen fit.
