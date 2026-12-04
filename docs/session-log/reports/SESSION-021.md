# SESSION-021: launcher platform removed; maximum-depth game-over rule

## 1. Session Metadata
- Session: 021
- Date: 2026-12-04
- Objective: remove the launcher platform (the last static body) and replace the height-based danger line with a maximum-depth game-over rule for the upward-shooting gameplay.
- Starting branch / commit: `main` / `3293ee8`, with SESSION-019 and SESSION-020 uncommitted in the working tree
- Ending commit: not committed (owner review first)
- Machine: Windows 11, RTX 3070, Godot 4.7.2; native libraries from the existing `bin/` builds (Rust unchanged)

## 2. Objective and Scope
- Owner brief:
  1. Remove the launcher platform and its collision, rendering, trajectory and configuration. Keep the walls and the floor, and keep the launcher working.
  2. Replace the height-based game over with a configurable maximum depth, measured downward from the open top on the jellies' real bounds. Adapt the HUD, the effects and the tests.
  3. No solver change; wall adhesion unchanged; Rust/GDScript parity kept.
  4. Run the full test set. Export APKs, but claim no device validation unless the APK was installed and tested. No commit.
- **Owner decision (asked before implementing):** gravity pulls every non-stuck jelly onto the floor (y 770), so a literal "deepest jelly bottom" would end the game at the first landing. The owner chose **the hanging pile only**: jellies attached to a wall and not resting on the floor count. Floor jellies are left to the launcher-jam rule.

## 3. Initial State
- `JellyPopLevel.launcher_outline()` and `static_outlines()` described the launcher base, a wedge on the floor. `JellyPopGame._ready()` built it into `static_bodies`; `clear_of_statics()` cleared merge results out of it; `LevelRenderer._draw_launcher_base()` drew it. Ten game tests used it [V, code].
- `trajectory()` didn't check the base. `LauncherRenderer` used only the point `LAUNCHER_TOP`, not the base [V, code].
- Height rule (`_update_danger`): a jelly older than `danger_grace` (1.5 s) with `aabb.position.y < danger_line_y` (170) for `danger_time` (3 s) ended the game. Also: `danger_level()`, the dashed line in `GameEffects`, the HUD "DANGER!" label and two tests [V, code].

## 4. Implementation Summary
- **`scripts/gameplay/jellypop_level.gd`**:
  - Removed `STATIC_PARTICLE_RADIUS`, `launcher_outline()` and `static_outlines()`.
  - Added `CONTAINER_TOP_Y = 0.0` (the open top, the zero of depth) and `depth_of(y) = y - CONTAINER_TOP_Y`.
  - `LAUNCHER_TOP` (240, 716) and `launch_point()` are unchanged and are now documented as the launcher pivot.
- **`scripts/gameplay/jellypop_config.gd`**: the "Danger" group became "Game over".
  - Removed `danger_line_y`, `danger_time` and `danger_grace`.
  - Added `max_depth` (716), `depth_time` (3 s) and `floor_contact_tolerance` (1 px).
  - Renamed `danger_recovery_rate` to `timer_recovery_rate` (value unchanged at 2).
  - `jam_time` is unchanged.
- **`scripts/gameplay/jellypop_game.gd`**:
  - Removed `static_bodies`, `_static_params` and the static-body construction.
  - `clear_of_statics()` became `clear_of_bounds()`, a single clamp into the walls and above the floor. This gives the same result the old function gave with no static body, since the clamp is idempotent.
  - `danger_timer` became `depth_timer`, `_update_danger()` became `_update_loss_timers()`, and `danger_level()` became `depth_level()`.
  - New `is_hanging()`, `pile_depth()` and `pile_too_deep()` (section 5).
- **`scripts/rendering/level_renderer.gd`**: removed the base drawing and its colours.
- **`scripts/rendering/game_effects.gd`**: `_draw_danger_line()` became `_draw_depth_line()`. It draws a dashed line at y `CONTAINER_TOP_Y + max_depth`; while the timer runs, the band below the line glows.
- **`scripts/ui/game_hud.gd`**: `danger_label` became `warning_label`. It shows "TOO DEEP!", or "LAUNCHER BLOCKED!" when the jam timer is further along.
- **Unchanged**:
  - `scripts/physics/` and `rust/`: `git diff --quiet` against HEAD shows no change.
  - `wall_adhesion.gd`: last modified before the SESSION-020 report. Its doc comment still names the launcher base as an example of a static body that is never examined.
  - `launcher_renderer.gd`, the launch speed, gravity, merges, tiers, Grip, audio and the jam rule.
- **`tests/run_game_tests.gd`** (171 → 199 checks):
  - `[level]`: no body in the world before the first shot; the bounds; the depth reference; `clear_of_bounds`; a jelly dropped over the launcher lands on the floor and blocks the launch spot.
  - `[shot]`: a straight-up shot stays inside the bounds and falls back onto the floor without sticking; ±60° shots start at the launch point and fly up-left or up-right.
  - Grip drag 2: a jelly is now pressed into the floor under the launcher, and the check tests no particle past the floor. The old version pointed at y 836, which lies under the HUD's bottom bar, so the pointer never moved and the old check was vacuous (section 7).
  - Four depth sections (section 6) replace the two danger tests.
  - Restart: no body remains. The statics-never-moved test is removed. The adhesion "not statics" test became "floor not sticky".
  - The adhesion regression drop now lands on the floor under the launcher.
- **Docs**: `JELLYPOP-MVP.md` (level, static bodies, merges, game over and depth-rule sections, tests); `MANUAL-TEST-CHECKLIST.md` (G1, G7, G10, G11, G20); `README.md` (game-over rule, file list, limitations, milestones); `BASELINE-STATUS.md`; `HANDOVER.md`; this report and `SESSION-021-data/`.

## 5. Architectural Decisions
### D-021-1: exact game-over logic
- **Old:** `in_danger` = any jelly with `age >= 1.5` and `body.aabb.position.y < 170` (top edge above the line). `danger_timer` builds up while `in_danger`, and drains at 2× otherwise. Game over at `danger_timer >= 3` or `jam_timer >= 4`.
- **New:**
  - `is_hanging(j)` = `adhesion.pinned_count(j.body) > 0` and `j.body.aabb.end.y < 770 - floor_contact_tolerance`.
  - `pile_depth()` = max over hanging jellies of `depth_of(j.body.aabb.end.y)` = `aabb.end.y - 0`, or -1 when nothing hangs.
  - `pile_too_deep()` = `pile_depth() > max_depth` (strict).
  - `depth_timer` builds up while too deep and drains at 2× otherwise.
  - Game over at `depth_timer >= depth_time` (3 s) or `jam_timer >= jam_time` (4 s).
- `aabb.end.y` is the lowest particle centre plus the particle radius, which is the collision edge, so the rule uses the bounds and not the centre (tested: the bottom edge past the limit with the centre above it ends the game).
- No age grace: a flying jelly has no pins, so it never counts. A merge result counts once it touches a wall.
- A jelly held by Grip has its pins suspended, so it doesn't count. Lifting a stuck jelly off with Grip is the player's remedy.

### D-021-2: max_depth default 716 (the launcher's height)
- The probe (`depth_probe_rust.txt`) shot tiers 0 to 2 at every angle from −78° to 78° in 3° steps into an empty container.
  - From 0° to ±3° the jelly lands on the floor.
  - From ±6° on, every shot hangs; the bottom edge lies at depth 136 to 695, deeper for wider angles.
  - The deepest is 695.2, tier 2 at 78°.
- So 716 lets every single shot hang within the limit, and the pile may not hang below the launcher pivot.
- Lower limits end games almost at once with random aim (section 6.1). The value is a config export for the playtest.

### D-021-3: the launch point stays where it was
- With the base gone, a shot still starts at (240, 712 − r), 58 px above the floor at its lowest edge. Lowering it would change the launcher, which the brief says to keep working, not to redesign.

## 6. Verification and Testing
| Check | Result |
|---|---|
| `run_game_tests.gd`, Rust | PASS, 199/199, exit 0 |
| `run_game_tests.gd`, GDScript | PASS, 199/199, exit 0; PASS/FAIL lines identical to Rust (`diff`) |
| `run_tests.gd` (lab) | PASS, exit 0 |
| `run_render_invalidation_tests.gd` | PASS, 108 |
| `run_native_backend_tests.gd` | PASS, 57 (its 16 ERROR lines are the deliberate argument-checking cases between its "expected errors" markers) |
| `run_backend_tests.gd` | PASS, 31 |
| `run_collision_tests.gd`, Rust and GDScript (full, default mode) | PASS on both, exit 0 |
| `tests/parity/run_parity.ps1 -Quick` | PASS (section 6.2) |
| `--editor --quit`, main scene 300 frames headless | exit 0, no script errors |
| Main scene windowed, 900 frames (Rust) | Exit 0, no script errors. "2 ObjectDB instances were leaked at exit" / "1 resources still in use" printed; this warning was already there before (SESSION-020 §6) |
| Windowed screenshots (`SESSION-021-data/screens/`) | Start (no base, depth line just under the launcher), aiming guide, hanging jellies within the limit, the "TOO DEEP!" warning with the lit band, game over. Inspected by eye |
| 3-minute random-aim soak at 716, Rust and GDScript | Identical results on both backends (`soak716_*.txt`) |
| Android APKs (`export_apk.ps1 -Kind game -WorkingTree`) | PASS: debug and release exported, 0 errors in the logs, 16 KB alignment and signature PASS, arm64 only |
| Install and run on a device | **NOT RUN**: `adb devices` lists no device |
| `cargo test`, full parity | NOT RUN (no solver change) |
| Hands-on play | NOT RUN |

Depth checks (both backends, `game_tests_*.txt`):
- **Measurement:** one jelly of each tier 0 to 6 hangs. Each depth is its bottom edge (depths 81, 79, 174, 189, 302, 339, 475), and the pile depth is the deepest of them.
- **Threshold:** a pile depth equal to `max_depth` is allowed; 0.01 px deeper is too deep.
- **Excluded:** a jelly in flight; jellies on the floor; a floor-corner jelly that is pinned (3 pins) but rests on the floor. A full floor alone doesn't trigger the rule.
- **Within the limit:** tiers 0, 3 and 6 with their bottom edge at 703 to 705 keep playing for 6 s. Two 78° tier-2 shots hang at 695.2, and the game goes on.
- **Crossing:** tiers 0, 3 and 6 with the bottom edge at 723 to 725 and the centre at 648 to 700, above the line. In each case the game is still on 3 ticks before 3 s and over 7 ticks after.
- **Recovery:** the timer counts and the HUD shows "TOO DEEP!". Gripping the jelly removes it from the pile, the timer drains to 0 and the game continues.
- **Game over:** ends Grip and blocks shooting, aiming and merges.

### 6.1 Measurements (random aim, uniform −78° to 78°, shooting whenever allowed, no Grip, 3 simulated minutes, Rust)
| max_depth | Games ended | By depth / jam | Mean length |
|---|---|---|---|
| 560 | 46 | 46 / 0 | 3.8 s |
| 640 | 35 | 35 / 0 | 5.1 s |
| **716 (default)** | 8 | 7 / 1 | 21.1 s (6.4 to 60.7) |

At 716, the jellies that ended games (`depth_soak_diag_rust.txt`) were tiers 0 to 6 stuck low on a wall, with their bottom edge 2 to 52 px above the floor (5 of 7 within 11 px). They hit a wall low, or slid down to the floor corner and stuck just short of it. For comparison, SESSION-020 measured 7.7 s with the danger line and 67 s without adhesion, with a different seed and setup.

### 6.2 Parity
`tests/parity/run_parity.ps1 -Quick`: **PASS**, exit 0 (`parity_quick.txt`).
- 52 scenarios, 26,458 ticks, 0 structural mismatches.
- Position, previous position, velocity, inverse mass, bounds, centroid and contact points are identical.
- `rotation` differs by up to 4.441e-16 and `rest offset` by up to 4.557e-19, as in earlier sessions.
- The negative control (one input value off by one ulp) is detected.

The game rule doesn't touch the solver, so this confirms the physics is unchanged. The game-level parity is the identical 199-check output and the identical soak on both backends.

## 7. Issues and Limitations
- **The depth rule mostly fires from jellies just above the floor.** With gravity downward, wall-stuck jellies near the floor corners sit only a few px above it, so they count as hanging below the line. The random-aim bot loses this way in about 21 s. Possible remedies for the owner, none implemented:
  - a larger `floor_contact_tolerance`, so a jelly within some px of the floor counts as on the floor;
  - a deeper `max_depth`;
  - counting only jellies whose top is above the line.
- **Without the base, straight shots fall back onto the launch spot.** A 0° to ±3° shot lands on the floor under the launcher and blocks it (tested). The bump and the jam rule handle it as before, but it will happen more often than with the wedge, which used to deflect jellies aside.
- **The max-depth line runs through the launcher pivot** (y 716), just under the loaded jelly (screenshot 1). That's a readability question for the playtest.
- **The floor is hidden by the HUD's bottom bar** (y about 770 and below), which was already true before this session. Floor-corner jellies therefore sit partly behind the bar.
- **Correction to an earlier test (SESSION-020 and before):** Grip drag 2 moved the pointer to y 836, under the HUD's bottom bar, which takes the event. The jelly was never pushed, so "cannot be pulled through the launcher base" passed without being exercised. The rewritten test asserts that the pointer moved and that the jelly reached the floor (lowest edge 770.00). `SESSION-020.md` is not edited.
- **Stale comment:** `wall_adhesion.gd` still mentions "the launcher base" as an example of a static body. The file was left untouched on purpose.
- Device validation: **none**. The APKs are built but not installed.

## 8. Git Checkpoint
- Nothing committed or pushed.
- Changed since `3293ee8` (SESSION-019, 020 and 021 together):
  - `README.md`, `docs/MANUAL-TEST-CHECKLIST.md`, `docs/architecture/JELLYPOP-MVP.md`, `docs/session-log/BASELINE-STATUS.md`, `docs/session-log/HANDOVER.md`;
  - `scripts/gameplay/jellypop_config.gd`, `jellypop_game.gd`, `jellypop_level.gd`;
  - `scripts/rendering/game_effects.gd`, `level_renderer.gd`, `scripts/ui/game_hud.gd`;
  - `tests/run_game_tests.gd`.
- New: `scripts/gameplay/wall_adhesion.gd` (+ `.uid`), `reports/SESSION-019.md`, `SESSION-020.md`, `SESSION-021.md` and their `-data/` folders.
- Owner files left untouched: `session-info.md`, `export_presets.cfg`, `rust-migration.md`, `images/*`.
- APKs (git-ignored `build/`): `build/jellypop-game-3293ee8-wt-depth-rule/apk/`:
  - `jellypop-game-release.apk` (sha256 `294737CC…F369C5`);
  - `jellypop-game-debug.apk` (sha256 `23F72779…737688`).

## 9. Next Steps
1. Connect the M52, then `adb install -r` the release APK, launch it and check logcat.
2. Owner playtest, G1 to G20, with attention to:
   - G10 and G11: the depth rule and how near-floor wall jellies feel;
   - G1: whether the depth line is readable;
   - G2: straight shots blocking the launcher.
3. Owner decisions:
   - `max_depth` and `floor_contact_tolerance` tuning, or another way to count near-floor jellies;
   - keep the open, base-less container;
   - when to commit SESSION-019 to 021 (mixed in the same files).

## 10. Session Summary
The launcher platform is gone, and the level has no static body. The danger line is replaced by a maximum-depth rule: the game ends when the hanging pile (wall-attached jellies off the floor) has its lowest bottom edge more than `max_depth` (716 px) below the open top (world y 0) for 3 s. 199 game checks pass on both backends with identical output, and the other suites pass. Debug and release APKs are exported but not installed on any device. With random aim, games now last 21 s on average. They end mostly by jellies stuck to a wall just above the floor, which is a tuning question for the playtest.
