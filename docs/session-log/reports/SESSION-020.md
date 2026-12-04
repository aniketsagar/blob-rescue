# SESSION-020: open-container level for the wall-adhesion playtest

## 1. Session Metadata
- Session: 020
- Date: 2026-12-04
- Objective: remove the internal platforms and lips so the owner can play wall adhesion (SESSION-019) in an open container; build a test APK for the Galaxy M52.
- Starting branch / commit: `main` / `3293ee8`, with SESSION-019 uncommitted in the working tree
- Ending commit: not committed (owner review first)
- Machine: Windows 11, RTX 3070, Godot 4.7.2; native libraries from the existing `bin/` builds (Rust unchanged)

## 2. Objective and Scope
- Owner brief: remove all internal horizontal platforms and vertical lips; keep only the left wall, right wall and floor; keep wall adhesion exactly as it works; no change to the Rust solver, the launcher, merging, tiers or other gameplay systems; update tests and docs; no platform bodies or platform assumptions left in the active scene. Then: game tests on both backends, parity, a windowed run, an Android test APK installed with `adb install -r` on the M52, launched and checked. No commit or push. Keep the SESSION-019 report and data.
- Interpretation: the launcher base (a static wedge on the floor) is part of the launcher, so it stays. It is the only static body left.

## 3. Initial State
- `JellyPopLevel.PLATFORMS` held 7 rectangles (left, right and centre shelves, two upper shelves, two vertical lips), built as static soft bodies in `JellyPopGame._ready()` through `static_outlines()`, drawn by `LevelRenderer._draw_platform()`, and checked by the aiming guide `trajectory()` [V, code].
- SESSION-019 game tests: 169 checks. Ten of them used platform geometry: level statics, shot against the centre shelf, different-tier contact in the left shelf's cup, the Grip drag under the centre shelf, the adhesion test against a lip, and the three regression scenarios on the centre shelf [V, code].

## 4. Implementation Summary
- **`scripts/gameplay/jellypop_level.gd`**: removed `PLATFORMS` and `rect_outline()`; `static_outlines()` returns only the launcher outline; the class comment describes the open container.
- **`scripts/gameplay/jellypop_game.gd`**: `trajectory()` no longer checks platform rectangles (it stops at a wall or the floor); comments of `trajectory`, `_update_grip_target`, `merge_position` and `clear_of_statics` updated. `clear_of_statics()` is unchanged: it still clears merge results of the launcher base, walls and floor.
- **`scripts/rendering/level_renderer.gd`**: removed `_draw_platform()` and the platform colours; the launcher outline colour constant is renamed `LAUNCHER_EDGE` (same value).
- **`scripts/gameplay/wall_adhesion.gd`**: two doc-comment lines only ("as at a static body"; "static bodies (the launcher base) are not bounds"). The code is byte-for-byte unchanged (`diff` against a copy taken before the edit shows only lines 16, 30 and 31, all comments).
- **`scripts/gameplay/jellypop_config.gd`**: the gravity comment no longer says "upper shelves"; the value is unchanged.
- **Unchanged**: launcher, launch speed, gravity, danger line, merge rules, tiers, Grip, audio, `scripts/physics/`, `rust/`.
- **`tests/run_game_tests.gd`** (169 → 171 checks):
  - `[level: open container]`: only one static body (the launcher base) with inverse mass 0 everywhere; it lies below the launcher apex; a grid sampled every 8 px between the walls above the base hits no static body; `clear_of_statics` moves a circle out of the base.
  - `[shot: open container]` replaces "shot vs platform": the straight-up guide is not cut short; a straight-up shot climbs to centre y 83; no particle enters the base.
  - Different tiers: now stacked in the left corner (tier 0 on tier 1, against the wall); they touch in 117 of 120 steps and do not merge.
  - Grip drag 2: a jelly is pushed down onto the launcher base toward a point below the floor; its centre never enters the base or goes below the apex.
  - Wall adhesion "only the container walls": a jelly thrown at the launcher base's slope (closest gap -0.86 px, i.e. in contact) gets no pin and keeps every mass; the floor case is unchanged.
  - Wall adhesion "no sliding": settling window 1 → 20 s and measurement window 20 → 30 s (was 10 → 20 s); threshold unchanged at 0.05 px. See section 7.
  - Regression scenarios with adhesion on and off: a drop onto the launcher base (75 steps), two jellies colliding in mid-air, three straight-up shots; each still bit-identical with a measured wall gap precondition (163, 146, 186 px).
- **Docs**: `JELLYPOP-MVP.md` (open-container level paragraph, test list, adhesion section), `MANUAL-TEST-CHECKLIST.md` (G1, G7, G20), `README.md` (file list), `BASELINE-STATUS.md`, this report and `SESSION-020-data/`. `SESSION-019.md` and `SESSION-019-data/` are unchanged.

## 5. Architectural Decisions
### D-020-1: the launcher base stays as the only static body
- Reasoning: it belongs to the launcher, which the brief says not to change; without it jellies would rest on the launch spot from the first shot.
- Alternative: an empty `static_bodies` list (needs launcher and jam changes).
- Trade-off: one static body remains; it is not sticky (tested).

### D-020-2: platform-dependent tests rewritten, not deleted
- Each old check was replaced by the nearest check that the open container can still make (unobstructed shot, contact held by gravity in the corner, drag against the launcher base, non-sticky static body). The adhesion regression scenarios keep their measured "no wall contact" precondition.

## 6. Verification and Testing
| Check | Result |
|---|---|
| `run_game_tests.gd`, Rust | PASS, 171/171 |
| `run_game_tests.gd`, GDScript | PASS, 171/171; PASS/FAIL lines identical to Rust (`diff`) |
| `run_tests.gd` (lab) | PASS, 43 |
| `run_render_invalidation_tests.gd` | PASS, 108 |
| `run_native_backend_tests.gd` | PASS, 57 |
| `run_backend_tests.gd` | PASS, 31 |
| `run_collision_tests.gd` quick, Rust and GDScript | PASS, 40 each |
| `tests/parity/run_parity.ps1 -Quick` | PASS: particle state identical; rotation 1.388e-17, stiffness 1.110e-16 (as before); negative control detected |
| `--import`, `--editor --quit`, main scene 300 frames headless | Clean (a first `--import` crashed with a segmentation fault and did not recur on a rerun; cause not established) |
| Main scene windowed, 900 frames (Rust) | Exit 0, no script errors. 2 of 4 runs printed "2 ObjectDB instances were leaked at exit" / "1 resources still in use at exit"; a clean checkout of `3293ee8` (temporary worktree, removed afterwards) shows the same in 1 of 3 runs, so it was there before this session. Not seen in a `--verbose` run |
| 3-minute simulated soak per mode (adhesion on, off), Rust and GDScript | 0 invariant violations; results identical on both backends apart from timing (`soak_3min_*.txt`) |
| Android test APKs (`export_apk.ps1 -Kind game -WorkingTree`) | PASS: debug and release exported, 0 errors in the export log, 16 KB alignment and signature PASS, arm64 only |
| `adb install -r` on the Galaxy M52, launch, startup/physics/render check | **NOT RUN**: `adb devices` lists no device and Windows shows no Android USB device |
| `cargo test`, full parity, full collision suite | NOT RUN (no solver change) |
| Hands-on play | NOT RUN |

### 6.1 Measurements
- **Hanging jellies, 120 s each, both walls** (`hang_probe_rust.txt`): tiers 0, 3 and 5 are within 0.01 px of their final height from 10 s on. Tier 6 moves +0.075 px between 10 and 20 s, +0.006 px between 20 and 30 s, then stays within ±0.004 px up to 120 s (6 pins, area at least 0.998, finite). No sliding; slower settling of the largest tier.
- **Shot angle vs where the jelly ends** (`angle_probe_rust.txt`, single shots, tiers 0 to 2, positive angles): with adhesion, 0° and 3° drop back to the floor. **Every angle from 6° to 78° sticks to a wall**. At 6° the top of the jelly ends at y 229 to 330. At 9° to 15° it ends at y 60 to 153, above the danger line (y 170). From 18° on it ends below the line, lower for wider angles (y 604 to 635 at 78°). Without adhesion, every shot ends on the floor (y 579 to 729).
- **3-minute soak, random angles from -78° to 78° plus Grip** (`soak_3min_rust.txt`):
  - Adhesion on: 23 games ended, all by the danger line, mean length 7.7 s. Jellies were attached 74% of jelly-ticks; pins per attached jelly averaged 5.12 (max 7, 50% of a ring); none stayed under 0.90 area for 5 s.
  - Adhesion off: 2 games ended, both by launcher jam, mean 67.3 s.
  - The bot aims uniformly at random. A player who avoids the band about 6° to 16° either side of vertical would not lose this way, but that band is part of the aiming cone.

## 7. Issues and Limitations
- **Danger-line interaction (gameplay, the main finding).** In the open container, shots from about 9° to 15° off vertical stick to a wall above the danger line. The jelly stays there permanently and ends the game about 3 s after its 1.5 s grace. In SESSION-019 the upper shelves (y 300) and the platform layout stopped many of these shots. The brief asked for no change to the danger line, the launcher or adhesion, so nothing was tuned. Possible remedies for the owner: ignore wall-attached jellies for danger; restrict adhesion to below the danger line; lower the danger line. None is implemented.
- **Almost every shot sticks.** Only near-vertical shots reach the floor, so the floor fills only from those, from jellies dropped onto attached ones, and from merges. Whether that is fun is for the playtest to decide.
- **Correction to SESSION-019 §6.1 (tier 6 "no sliding").** That test threw tier 6 at the right wall at y 470. Its bottom hangs at y 564.9 (this session's probe), below the old right shelf's top (y 560), so in SESSION-019 the shelf partly supported it. Hanging freely, it settles more slowly (above). The pinned particles never moved in either session. `SESSION-019.md` is left unchanged.
- **Flattened small jellies** (SESSION-019 §7): not re-measured at length. The 3-minute open-container soak had none under 0.90 area for 5 s.
- **Device check not done**: no phone connected (section 6).
- The intermittent exit warnings and the one-off import crash are pre-existing or unexplained, not caused by this change (section 6).

## 8. Git Checkpoint
- Nothing committed or pushed.
- Changed since `3293ee8` (SESSION-019 and SESSION-020 together): `docs/MANUAL-TEST-CHECKLIST.md`, `docs/architecture/JELLYPOP-MVP.md`, `docs/session-log/BASELINE-STATUS.md`, `README.md`, `scripts/gameplay/jellypop_config.gd`, `scripts/gameplay/jellypop_game.gd`, `scripts/gameplay/jellypop_level.gd`, `scripts/rendering/level_renderer.gd`, `tests/run_game_tests.gd`.
- New: `scripts/gameplay/wall_adhesion.gd` (+ `.uid`), `reports/SESSION-019.md`, `SESSION-019-data/`, `reports/SESSION-020.md`, `SESSION-020-data/`.
- Owner files left untouched: `session-info.md`, `export_presets.cfg`, `rust-migration.md`, `images/*`.
- APKs (in the git-ignored `build/` folder, with the export logs and `source.txt`): `build/jellypop-game-3293ee8-wt-open-container/apk/jellypop-game-release.apk` (sha256 `015B9DF2…5C162`) and `jellypop-game-debug.apk` (sha256 `3E77F745…573C2`).

## 9. Next Steps
1. Connect the M52 (USB debugging on, unlocked). Then install the release APK with `adb install -r` (or re-export it), launch it, and check logcat for startup, physics and rendering errors.
2. Owner playtest (checklist G1 to G20), with the danger-line band in mind.
3. Owner decides on the danger-line interaction, whether to keep adhesion and the open container, and when to commit.

## 10. Session Summary
The platforms and lips are gone. The level is an open container (walls, floor, launcher base), and wall adhesion is unchanged. 171 game checks pass on both backends with identical output, and the other suites and quick parity pass. Debug and release APKs exported cleanly, but no phone was connected, so they are not installed. In the open container, every shot 6° or more off vertical sticks to a wall. Shots about 9° to 15° off vertical stick above the danger line and end the game: in a random-aim soak, games lasted 7.7 s with adhesion against 67 s without.
