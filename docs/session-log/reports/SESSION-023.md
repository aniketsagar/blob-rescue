# SESSION-023: Blob Rescue prototype

## 1. Session Metadata
- Session: 023
- Date: 2026-12-05
- Objective: a playable prototype of a new mechanic. A big translucent blob holds baby jellies; the player shoots explosive jellies to blast openings and rescue the babies without hitting them.
- Starting branch / commit: `main` / `d26121f`, in sync with `origin/main`.
  - The working tree had the owner's uncommitted `project.godot` change: `run/main_scene` set to `res://scenes/main/jellypop_puzzle.tscn`.
  - It also had the owner's untracked files.
- Ending commit: not committed (owner request)
- Machine: Windows 11, RTX 3070, Godot 4.7.2; native library from the existing `bin/` build

## 2. Objective and Scope
- **Owner brief, summarised:**
  - a separate scene with a container (walls, floor, ceiling), the bottom launcher, one large irregular translucent low-elasticity blob, several baby jellies inside it, and a minimal UI;
  - explosive jellies explode on contact with the blob, reduce its health and leave persistent, growing openings;
  - babies escape physically through openings into a safe area;
  - a direct hit kills a baby and fails the level; all babies rescued wins; there is a restart action.
- **Out of scope:** solver changes, adhesion changes, rotation-independent anchors, fluid simulation, elaborate destruction, profiling, scores, progression, commits.

## 3. Initial State
- **Checked in code:**
  - `JellyPopGame` offers hooks for a new mode: `_build_level`, `_apply_attachments`, `_resolve_merges`, `_update_loss_timers`, `depth_rule_enabled`, `jelly_color`, `_trajectory_blocked`, `_submit_best`, restart and the step callback.
  - Static bodies (`SoftBody2D.build_static_outline`) collide on both backends and can be added and removed between steps.
  - The collision solver pairs bodies by AABB overlap and has no special path for static bodies.
- A dynamic soft-body ring can't hold other bodies inside it: contacts and penetration recovery push overlapping bodies apart, and a ring springs back from dents. So the blob could not simply be one big jelly.

## 4. Implementation Summary
**Scene `scenes/main/blob_rescue.tscn`, in draw order:**
- `BlobRescueGame` (root), `Camera2D`, `World` (backend auto);
- `Level` (`LevelRenderer`: walls and floor);
- `Scenery` (`BlobRescueRenderer`, front = false: ceiling and safe zone);
- `Jellies`;
- `Blob` (`BlobRenderer`, over the jellies, so the babies show through);
- `Launcher` (`LauncherRenderer`), `Fx` (`BlobRescueRenderer`, front = true: blasts, texts, dead marker), `Sfx` (`GameSfx`);
- `UI/Hud` (`BlobHud`).

The merge game scene and every existing script are unchanged.

**`scripts/gameplay/blob_field.gd` (`BlobField`), the blob as a damageable material grid:**
- 16 px cells, each holding material in [0, 1]; a cell is solid at material ≥ 0.5.
- An irregular outline: a radius with three fixed sine lobes, so the shape is the same on every restart.
- Cavities for the babies are carved empty.
- `damage(at, radius, amount)` removes `amount × (1 − d/radius)` from cells within the radius, leaving a crater with an empty centre and a thinned rim. It is permanent and nothing regrows.
- `row_runs()`: the horizontal runs of solid cells in a row.
- `open_to_outside()`: a flood fill over empty cells to the border.
- `write_mask()`: one pixel per cell.

**`scripts/gameplay/blob_rescue_game.gd` (`BlobRescueGame extends JellyPopGame`):**
- **Box:** walls and floor are the world bounds; a static ceiling at y 100.
- **Blob collision:** one static `SoftBody2D` per row run of solid cells (29 bodies at the start), built with `build_static_outline` like the ceiling. After an explosion, only the rows whose solidity changed are rebuilt.
- **Babies:** 3 by default (`baby_count`, 1–5). They are tier-0 jellies, each with its own colour and bigger eyes, spawned in carved cavities. A baby is rescued and removed when its centre passes `safe_zone_top` (y 610).
- **Bombs:** tier-0 jellies, red, fired by the existing launcher and aiming (tap and drag, Space). A bomb explodes at its centre on the first tick it:
  - touches a solid blob cell;
  - touches a baby;
  - touches a wall, the floor or the ceiling;
  - or reaches its fuse (3 s).
  It is then removed.
- **Explosion** (`explode_at`, public):
  - blob damage (`explosion_radius` 56 px, `explosion_damage` 1.4) and the row rebuild;
  - blob health = `blob_max_health` (1000) × the remaining material fraction.
- **Baby death** (separate from blob damage, deterministic): a baby dies if the bomb touched it, or if the blast centre is within `baby_kill_distance` (14 px) of the baby's collision edge (its nearest particle circle).
  - A dead baby turns grey, keeps its place and gets a red cross.
  - The level fails at once.
  - Blob material does not shield babies, and the 56 px blast radius only affects the blob.
- **End of a run:**
  - win when every baby is rescued;
  - loss on the first death;
  - both call `end_game()` (world paused); `restart()` rebuilds the blob and the babies.
- **Off in this mode:** merging, wall adhesion, the depth and jam rules, score and best score.

**Rendering:**
- `scripts/rendering/blob_renderer.gd` (`BlobRenderer`) and `scripts/rendering/blob.gdshader`: the material grid becomes an L8 mask texture, stretched over the grid with linear filtering.
- The shader:
  - thresholds the interpolated material at 0.5, which gives one smooth outline with holes and dents;
  - fills it translucent blue, slightly denser deeper in;
  - draws a light rim;
  - adds a slow UV wobble for the fluid look.
- The mask is rewritten on `blob_changed` (restart and every explosion).
- `scripts/rendering/blob_rescue_renderer.gd`: ceiling, safe zone, blast flash and ring, "Saved!" and "Ouch!", the cross on a dead baby.

**UI, `scripts/ui/blob_hud.gd` (`BlobHud`):**
- top bar: blob health (number and bar), "Inside N Rescued n / total", Restart;
- a hint until the first shot;
- a result panel near the bottom: "All babies rescued!" or "A baby was hit!", with Restart;
- a pause panel with Resume and Restart (Esc or P).
- No score, best score or Grip UI.

**Tests:** `tests/run_blob_tests.gd`, 43 checks (section 6).

**Files:**
- all new:
  - `scenes/main/blob_rescue.tscn`;
  - `scripts/gameplay/blob_field.gd`, `blob_rescue_game.gd`;
  - `scripts/rendering/blob_renderer.gd`, `blob_rescue_renderer.gd`, `blob.gdshader`;
  - `scripts/ui/blob_hud.gd`;
  - `tests/run_blob_tests.gd`;
  - `.uid` files;
  - this report and `SESSION-023-data/`;
  - `docs/architecture/BLOB-RESCUE-PROTOTYPE.md`;
- edited: `README.md`, `BASELINE-STATUS.md`;
- no existing code file changed.

## 5. Architectural Decisions
### D-023-1: the blob is a static material grid, not a dynamic soft body
- **Why:**
  - babies have to sit inside the blob, which a soft-body ring can't hold (the solver pushes overlapping bodies apart);
  - holes need a shape that can have holes;
  - the brief asks for low elasticity and no fluid solver.
- **Cost:**
  - the blob never moves or wobbles physically; its fluid look is a shader effect;
  - its outline is quantised to 16 px cells, and the threshold shader smooths it only partly (the edge is visibly wavy at cell scale);
  - deformation is material removal, not displacement.

### D-023-2: blob collision as row-run static bodies
- One static body per horizontal run of solid cells uses the existing contact pipeline on both backends, with no new collision code.
- Few bodies (29 at the start) instead of one per cell.
- Only the rows an explosion changes are rebuilt.

### D-023-3: baby death by contact or a small kill distance
- It is deterministic and avoids "killed by a far-away blast": only a bomb touching the baby, or a blast centred within 14 px of its edge, kills.
- Blasts can still remove the material right up to a baby without harming it, which is what lets the player dig babies out.

## 6. Verification and Testing
| Check | Result |
|---|---|
| `run_blob_tests.gd`, Rust | PASS 43/43, exit 0 |
| `run_blob_tests.gd`, GDScript | PASS 43/43, exit 0; PASS/FAIL/INFO lines identical to Rust apart from the timing line |
| `run_game_tests.gd`, Rust and GDScript | PASS 199/199 each; PASS/FAIL lines identical to SESSION-021: **the merge game is unchanged** |
| `run_puzzle_tests.gd`, Rust and GDScript | 150/151 each: the one failure is "the main scene is still the game", caused by the owner's uncommitted `project.godot` main-scene change, not by code |
| Editor load; merge game scene and blob scene, 300 frames headless | exit 0, no errors, Rust backend |
| Windowed screenshots, Rust (`SESSION-023-data/screens/`) | 6 inspected |
| Hands-on play | NOT RUN |
| Android | NOT RUN (not requested this session) |

**The owner's 13 test points against the 43 checks:**
1. **Scene loads:** BlobRescueGame; 176 solid cells in 29 static bodies.
2. **Blob rendered:** shader material, drawn after the jellies, mask holds the material; screenshot 1.
3. **Babies inside and visible:** 3 babies, each a distinct colour, each in a closed pocket inside the outline; contained for 5 s (they settle 12 px into their cavity); screenshot 1.
4. **Bombs fire:** the launcher fires a bomb.
5. **Explodes on contact:** it explodes at the blob's underside, about (240, 400), and is removed.
6. **Health decreases:** 1000 to 986 after one shot.
7. **Visible deformation:** solid cells are removed, and the drawn mask shows the dent at the blast point; screenshots 2 and 3.
8. **Persistent openings:** over 12 shots at one spot, health only goes down (1000 → 858), and the targeted pocket opened after 7 shots.
9. **Babies escape:** blasting a shaft under a baby (keeping every blast ≥ 16 px from it) opens its pocket, and it falls out and is rescued while the others stay. **With launcher shots only**, aimed at the lowest material under the baby, it is free and rescued after 5 shots.
10. **Direct hit kills:** a blast 12 px under its edge kills it; it turns grey and stays. A bomb fired up the shaft at a baby explodes on it and kills it.
11. **Failure:** the level fails at once, no more shots, failure panel; screenshot 6.
12. **Victory:** with shafts under all three, all are rescued, the game is won and the win panel shows. In the screenshot run, launcher shots only (dig under a resting baby, never shoot while a baby moves) rescued **3 of 3 in 19 shots**, leaving the blob at 597/1000; screenshot 5.
13. **Restart:** playing again, health full, 3 babies inside, no bombs, counters reset; restarting twice keeps the same body count.

Also checked:
- a blast 47 px from the nearest baby edge kills nobody;
- step cost (headless, 33 bodies): **Rust 0.30 ms per tick, GDScript 13.6–14.0 ms per tick** (section 7).

## 7. Issues and Limitations
- **Approximations** (D-023-1):
  - the blob is static; its fluid look and low elasticity are visual, with no physical wobble or flow;
  - deformation is material removal (craters, thinning, holes), not displacement;
  - the outline is wavy at the 16 px cell scale.
- **GDScript backend cost:** 14 ms per physics tick in this scene (29 static blob bodies), against 0.3 ms on Rust. That's close to a 60 FPS frame budget for the Web fallback. Recorded, not optimised.
- **Babies stay put until the floor of their pocket goes.** A tunnel into the side of a pocket opens it (the flood fill says "open") but the baby doesn't move. In the 12-shot test the pocket opened after 7 shots and no baby came out. The player has to dig underneath.
- **Shooting while a baby falls is dangerous:** an early launcher-bot run killed the third baby by firing at it as it fell (`launcher_bot.gd.txt`).
- **Babies don't react to blasts** (no push); they only fall under gravity.
- **Bombs explode on any wall, floor or ceiling contact,** so a missed shot fizzles harmlessly; they are the same size as the babies (tier 0).
- **Screenshot 4** shows the opening and the "Saved!" text just after the baby left, not the baby mid-fall: it fell from the pocket to the safe zone between the screenshot script's checks.
- **Rust library load:** the import step logged "Failed to open `~jelly_physics.debug.dll`" again while other Godot processes were running; every scene and test run afterwards loaded Rust. It looks like a Windows file-copy collision between concurrent Godot processes (also SESSION-022 §6.6).
- **`project.godot`:** the owner's uncommitted main-scene change (the puzzle sandbox) is left as found. It makes one puzzle test fail.

## 8. Git Checkpoint
- Branch `main` at `d26121f` (= `origin/main`); nothing committed or pushed.
- **Untracked (new):** the files listed in section 4, `SESSION-023.md`, `SESSION-023-data/`, `docs/architecture/BLOB-RESCUE-PROTOTYPE.md`.
- **Modified:** `README.md`, `docs/session-log/BASELINE-STATUS.md`, and the owner's `project.godot` (untouched by this session).
- **Owner files untouched:** `session-info.md`, `export_presets.cfg`, `rust-migration.md`, `images/*`.

## 9. Next Steps
1. **Owner:** hands-on play of `res://scenes/main/blob_rescue.tscn`: is the dig-and-rescue loop fun? Tune `explosion_radius`, `explosion_damage`, `baby_kill_distance`, `baby_count` and the blob size (exports on the scene root).
2. **Owner decisions:**
   - should babies react to blasts (a push), and should a side opening let them crawl out;
   - smaller bombs than babies;
   - is the static blob's look acceptable, or should the blob move;
   - commit, and how `project.godot`'s main scene should be set.
3. If the GDScript fallback (Web) matters for this mode: fewer or larger blob bodies, measured first.

## 10. Session Summary
A separate Blob Rescue scene is playable. A static, damageable material grid (collision through row-run static bodies, drawn as one translucent shape by a threshold shader) holds three babies. Bombs from the existing launcher explode on contact, lower the blob's health and carve permanent craters that grow into openings, and babies fall through into the safe zone. A direct hit kills a baby and fails the level; rescuing all wins. 43 checks pass on both backends with identical results, and a launcher-only run rescued all three babies in 19 shots. The merge game's 199 checks are unchanged.
