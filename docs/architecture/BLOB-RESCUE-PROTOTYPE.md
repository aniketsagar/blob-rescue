# Blob Rescue prototype

**Status:** a playable prototype (SESSION-023), not played by a person yet. Scene: `scenes/main/blob_rescue.tscn`; run it from the editor (F6) or with `"$G" --path . res://scenes/main/blob_rescue.tscn`.

**Mechanic.**
- A big translucent blob in the box holds baby jellies.
- The player shoots explosive jellies (bombs) from the bottom launcher, aiming as in the game (drag and release, or Space).
- Explosions lower the blob's health and carve permanent craters and holes.
- Babies fall out through the openings and are rescued in the safe zone at the bottom.
- A bomb that touches a baby, or a blast centred within 14 px of a baby's edge, kills it, and the level fails.
- All babies rescued wins. Restart is in the top bar, in the result panel and on the R key.

## Code
| File | Role |
|---|---|
| `scripts/gameplay/blob_field.gd` | `BlobField`: the blob as a grid of material cells (16 px, solid at ≥ 0.5); irregular outline, baby cavities, `damage()` with linear falloff, row runs, flood-fill openness, mask writing |
| `scripts/gameplay/blob_rescue_game.gd` | `BlobRescueGame extends JellyPopGame`: ceiling, blob collision bodies, babies, bombs, explosions, rescue, win and loss; turns off merging, adhesion, depth and jam rules, and scores |
| `scripts/rendering/blob_renderer.gd`, `blob.gdshader` | The material as a linearly filtered mask through a threshold shader: one translucent shape with holes, a rim and a slow wobble |
| `scripts/rendering/blob_rescue_renderer.gd` | Ceiling and safe zone (behind); "Saved!" and "Ouch!", the cross on a dead baby (front) |
| `scripts/rendering/explosion_fx.gd` | `ExplosionFx` (SESSION-029): burst, ring, sparks, smoke, debris and camera shake |
| `tests/perf/` | Performance scene and the script that runs it on a phone |
| `scripts/ui/blob_hud.gd` | Blob health, babies inside and rescued, Music and SFX toggles, Restart, result and pause panels |
| `scripts/audio/blob_sfx.gd` | `BlobSfx extends GameSfx` (SESSION-024): music, synthesised launch, explosion, rescue, death and win sounds, the two switches, the limited `BlobRescue` bus |
| `tests/run_blob_tests.gd` | 129 headless checks, both backends (31 of them audio) |
| `tests/run_blob_audio_check.gd` | Windowed audio check: records the Master bus, checks overlap, toggles, restart, loop point and scene exit, prints levels |

## How it works
- **Blob collision:** every horizontal run of solid cells in a grid row is one static `SoftBody2D` (`build_static_outline`, particle radius 6). The existing contact pipeline makes bombs and babies collide with it on both backends. An explosion rebuilds only the rows whose solid cells changed.
- **Bombs:** a bomb explodes at its centre on the first tick it touches a solid cell, a baby, a wall, the floor or the ceiling, or after its 3 s fuse.
- **Explosion:** `BlobField.damage(centre, 56 px, 1.4)` removes `1.4 × (1 − d/56)` of material per cell. Blob health = 1000 × remaining material ÷ initial material.
- **Baby death** is independent of blob damage: the bomb touched the baby, or the blast centre is within `baby_kill_distance` of its edge. Blob material does not shield.
- **Blast push (SESSION-027):** after the kill check, each surviving baby whose centre is within `baby_push_radius` (90 px) of the blast gets `baby_push_speed` (350 px/s) x (1 - d/radius) ^ `baby_push_falloff` (1) away from it, added to its mean velocity and limited to `baby_push_max_speed` (500; never slows a faster baby). Material does not block it. The velocity becomes uniform, so wobble at that instant is dropped. Bombs are not pushed.
- **Rescue:** a baby whose centre passes `safe_zone_top` (y 610) is counted and removed.
- **Tunables** (exports on the scene root): blob centre and radius, cell size, max health, baby count (1–5), safe-zone top, explosion radius and damage, kill distance, fuse time, and the four blast-push values.

## Explosion feedback (SESSION-029)
- **Cosmetic only.** `ExplosionFx` listens to `exploded` and `restarted`; it adds no physics bodies, uses its own random generator and writes only `camera.offset`. Gameplay is the same without it.
- **Pools:** 4 blasts, 88 sparks, 56 debris, 28 smoke puffs; the oldest is reused. Debris starts at the cells `BlobField.removed_cells` reports.
- **Ripple:** `blob_renderer.gd` passes up to 4 blast points to `blob.gdshader`, which bends and brightens the drawn shape for 0.45 s. The blob does not move physically.
- **Camera shake:** 6 px, 0.22 s (`shake_amplitude` on `Explosions`; 0 = off). `BlobRescueGame._to_world()` subtracts the offset, so aiming is unaffected.
- Effects hold while paused and clear on Restart.

## Audio (SESSION-024)
- **Music:** `sound/spencer_yk-little-slimex27s-adventure-151007.mp3` (the project's only audio file, unmodified; −16.3 LUFS, peak −1.1 dBFS, 103.2 s). Starts once at scene entry and loops through win, failure and Restart; paused while the game is paused or Music is off; stopped when the scene leaves the tree. The file fades out by 101.9 s and then holds about 1.3 s of silence, so `music_loop_end` (101.9 s) seeks back to the start there.
- **Effects** (synthesised in code; there are no effect recordings in the project): `launch` on `JellyPopGame.shot` (only when a bomb is actually spawned), `explosion` on `BlobRescueGame.exploded` (once per detonation), `rescue` on `baby_rescued` (a two-note chirp, 6 % higher for each further rescue in a run), `death` on `baby_died` (a soft "uh-oh", starting 0.12 s late so the blast doesn't mask it), `win` on `outcome_changed` = WON (a C-E-G-C arpeggio, starting 0.22 s late, after the last rescue chirp). A failure has no separate sound; the death sound is it. Only `launch` has the 50 ms repeat block; the others are never skipped. Small random pitch on launch and explosion (±5 to 8 %).
- **Voices:** 8 players; a new sound takes a free one, or else the oldest. A further explosion within 0.12 s of earlier ones is 3 dB quieter per earlier one.
- **Levels** (exports on the `Sfx` node), peak and measured max momentary loudness: explosion −4 dBFS / −13.5 LUFS, death −10 / −15.8, win −5 / −16.7, rescue −8 / −19.2, launch −7 / −22.4; music gain −12 dB (median −28.9 LUFS).
- **Bus:** music and effects go to a `BlobRescue` bus (hard limiter, ceiling −1 dBFS) sent to Master. `BlobSfx` creates it on entering the tree and removes it when the last instance leaves; the project has no bus layout file, and the merge game and puzzle play on Master as before.
- **Switches:** Music and SFX in the top bar, independent, on at start, not saved. The merge game's saved Sound setting (`JellyPopGame.sound_enabled`) is ignored here.

## Approximations and limits
- The blob is static. It doesn't move, flow or bounce; the fluid look comes from the shader. Damage removes material, it doesn't displace it.
- The outline follows 16 px cells (wavy at that scale).
- The blast push is small for a baby inside its pocket (at most about 32 px of travel in the SESSION-027 probe); that it frees one through a side opening is not shown.
- Physics tick in this scene: Rust 0.3 ms, GDScript 14 ms (headless, SESSION-023).
