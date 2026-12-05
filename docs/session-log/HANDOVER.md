# Handover

**Written:** 2026-12-05, after SESSION-023 (Blob Rescue prototype).

This is the short "pick up here" note. History belongs in `reports/`, current state in `BASELINE-STATUS.md`. Replace this file when work pauses.

## How to resume
> Read CLAUDE.md, docs/session-log/HANDOVER.md, BASELINE-STATUS.md, docs/architecture/BLOB-RESCUE-PROTOTYPE.md, and SESSION-022 and SESSION-023. Check git status, then give me a context summary. Don't implement anything until I approve.

## Git state
- **Update 2026-12-05 (SESSION-024):** SESSION-023 (Blob Rescue) and SESSION-024 (its audio, `export_apk.ps1 -Kind blob`) are committed as `c0032c8` and pushed to `origin/main`; the main scene on `main` stays the merge game. Blob Rescue release APK from `c0032c8` installed on the M52 as its own app (`com.jellypop.blobrescue.release`, "Blob Rescue release"). Details: `reports/SESSION-024.md` §13. The rest of this note is from before that commit.
- **Checked out:** `main` at `d26121f`, the same as `origin/main`.
  - `d26121f` holds SESSION-022: the puzzle sandbox (normal and clinger jellies, sticky ceiling), its tests, report and data. The SESSION-022 series CSVs are ignored in `.gitignore`, not committed.
  - `feature/wall-adhesion-depth-rule` was fast-forwarded into `main`, and both are pushed.
- **SESSION-023 is not committed** (owner request; superseded, see the update above). Uncommitted:
  - new: `scenes/main/blob_rescue.tscn`; `scripts/gameplay/blob_field.gd`, `blob_rescue_game.gd`; `scripts/rendering/blob_renderer.gd`, `blob_rescue_renderer.gd`, `blob.gdshader`; `scripts/ui/blob_hud.gd`; `tests/run_blob_tests.gd`; their `.uid` files; `docs/architecture/BLOB-RESCUE-PROTOTYPE.md`; `docs/session-log/reports/SESSION-023.md` and `SESSION-023-data/`;
  - modified: `README.md`, `docs/session-log/BASELINE-STATUS.md`, and this file.
- **Owner files, untouched and not committed:**
  - `project.godot`: `run/main_scene` changed by the owner (to the puzzle, later to `res://scenes/main/blob_rescue.tscn`); not committed, at the owner's choice in SESSION-024.
  - `session-info.md`, `export_presets.cfg`, `rust-migration.md`, `images/*` (screenshots and generated `.import` files).

## Where we are
- **Merge game** (`scenes/main/jellypop_game.tscn`): unchanged since SESSION-021 (wall adhesion, open container, max-depth game over). 199/199 game checks on both backends, identical output [V, SESSION-023].
- **Puzzle sandbox** (`scenes/main/jellypop_puzzle.tscn`, SESSION-022): two jelly types, normal (blue, never sticks) and clinger (orange, sticks to walls and ceiling), switched with a button or T; enclosed box with a ceiling at y 100; no merging, no game over. The ceiling-attachment options (pin caps, per-tier caps, balanced anchors) exist but are opt-in and off. Not played by a person.
- **Blob Rescue** (`scenes/main/blob_rescue.tscn`, SESSION-023), playable prototype:
  - the blob is a **static material grid** (16 px cells), collided with through one static body per row of solid cells and drawn by a threshold shader as a translucent shape;
  - bombs from the launcher explode on contact, lower blob health and carve permanent openings; babies fall out into the safe zone (y ≥ 610);
  - a bomb touching a baby, or a blast centred within 14 px of a baby's edge, kills it and fails the level; rescuing all babies wins; Restart in the top bar, the result panel and R;
  - `run_blob_tests.gd` 43/43 on Rust and GDScript, identical; a launcher-only bot rescued 3/3 in 19 shots [V, SESSION-023];
  - physics tick 0.3 ms on Rust, 14 ms on GDScript [M].
  - Run it: open the scene in the editor and press F6, or `"$G" --path . res://scenes/main/blob_rescue.tscn`. Tunables are exports on the scene root.
- `scripts/physics/` and `rust/` are unchanged since the Rust migration.

## Next steps
1. **Owner:** play Blob Rescue. Is the dig-and-rescue loop fun? Tune `explosion_radius`, `explosion_damage`, `baby_kill_distance`, `baby_count` and the blob size.
2. **Owner decisions** (SESSION-023 §9):
   - should babies be pushed by blasts, and leave through side openings;
   - smaller bombs than babies;
   - is the static blob's look good enough, or should it move;
   - commit SESSION-023, and what `project.godot`'s main scene should be.
3. **Owner:** play the puzzle sandbox and choose its ceiling-attachment default (SESSION-022).
4. If Blob Rescue matters on the Web (GDScript fallback): reduce the blob's body count, measuring first.
5. **Older, still open:** install and playtest on the M52 (checklist G1–G20 in `docs/MANUAL-TEST-CHECKLIST.md`), tune `max_depth`, screen-lock test, other devices, release signing, iOS and native Web builds.

## Known issues (to decide, not fixed)
- **Blob Rescue:**
  - the blob never moves; the fluid look is only the shader, and the outline is wavy at 16 px;
  - a baby stays put until the material under it is gone; side openings don't free it;
  - firing while a baby falls can kill it;
  - babies aren't pushed by blasts; bombs are the same size as babies.
- **Puzzle sandbox:** the launcher is buried after 20–33 jellies, and further shots bump.
- **Merge game:** near-floor wall jellies end most games by depth (SESSION-021 §7); flattened small jellies on walls (SESSION-019); the depth line runs through the launcher pivot.
- **Exit warning:** intermittent "ObjectDB instances leaked at exit" on windowed exits (since SESSION-020).

## Gotchas
- **Rust library load:** with several Godot processes running, an import can log "Failed to open `~jelly_physics.debug.dll`" (Windows file-copy collision). Rerun; later runs load Rust. Check for `SoftBodyWorld: physics backend = rust`.
- **Build the native library first:** `pwsh rust/build.ps1` (add `-Android -NdkHome E:\Android\Sdk\ndk\29.0.14206865` for the phone).
- **Tests:** `run_blob_tests.gd`, `run_puzzle_tests.gd` and `run_game_tests.gd` all take `-- physics=rust|gdscript`. Windowed screenshot scripts can hang; run them under `timeout`.
- **Scratch scripts:** keep them out of `res://` or rename them to `.gd.txt` (copies live in `SESSION-0xx-data/`).
- **Test input:** pointer events at world y ≥ 770 (under the HUD's bottom bar) never reach the game.
- **Physics:** `Vector2` is 32-bit. Solver changes go into both implementations, then parity, backend and collision suites.
- **APKs:** `pwsh tests/android/export_apk.ps1 -Kind game -OutDir <absolute empty folder> [-WorkingTree]`; outputs under the ignored `build/`.
- **Godot path:** `E:\Godot_v4.7.2-stable_win64.exe` is a folder; use the `..._console.exe` inside it.
- **Tools:** `gh` is not installed; open pull requests in the browser.
- **Docs:** LF line endings. Session reports are append-only.

## Machine and phone state
- **Toolchain:** Android NDK r29 in `E:\Android\Sdk\ndk\29.0.14206865`, Rust target `aarch64-linux-android`.
- **Phone (M52):** `com.jellypop.rustgame.release` (from `5182142`) and `com.jellypop.rustbench.release`. The SESSION-021 APKs in `build/jellypop-game-3293ee8-wt-depth-rule/apk/` were never installed.
- **Not under git:** `rust/target`, `bin/windows`, `bin/android` and `build/`.
