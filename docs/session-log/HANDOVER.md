# Handover

**Written:** 2026-12-04, after SESSION-021, the construction-puzzle plan and the commit.

This is the short "pick up here" note. History belongs in `reports/`, current state in `BASELINE-STATUS.md`. Replace this file when work pauses.

## How to resume
> Read CLAUDE.md, docs/session-log/HANDOVER.md, BASELINE-STATUS.md, docs/architecture/JELLYPOP-MVP.md, docs/architecture/CONSTRUCTION-PUZZLE-PLAN.md and SESSION-019 to SESSION-021. Check git status, then give me a context summary. Don't implement anything until I approve.

## Git state
- **Checked out:** `feature/wall-adhesion-depth-rule`, which tracks `origin` and is in sync with it.
  - `4dd2152` holds SESSION-019 to 021: code, tests, docs, reports, data, and the construction-puzzle plan.
  - `28b2f10` is a docs commit recording that commit in this file and `BASELINE-STATUS.md`.
- **`main` = `origin/main` = `3293ee8`.** The branch is **not merged** and no pull request is open. Earlier work was committed directly to `main`; the owner decides whether to merge, fast-forward or open a PR: https://github.com/aniketsagar/soft-body-exp/pull/new/feature/wall-adhesion-depth-rule
- **Not committed, on purpose** (owner files, untouched):
  - `session-info.md`, `export_presets.cfg`, `rust-migration.md`;
  - `images/tangled-1.png`, `images/Screenshot 2026-12-04 172803.png`, `images/Screenshot 2026-12-04 223718.png`;
  - the generated `images/*.import` files.

## Where we are
- **SESSION-019, wall adhesion:** every jelly sticks permanently to the side walls. Particles are pinned between steps (inverse mass 0), with no solver change. Switch: `JellyPopConfig.wall_adhesion_enabled`.
- **SESSION-020, open container:** the platforms and lips are removed.
- **SESSION-021, launcher platform and game over:**
  - The launcher base is removed, so the level has no static body; walls and floor are the world bounds.
  - The danger line is replaced by a **maximum-depth rule**: game over when the hanging pile has its lowest bottom edge (`aabb.end.y`) more than `max_depth` = 716 px below the open top (world y 0) for 3 s.
  - The hanging pile is the wall-attached jellies whose bottom edge is more than 1 px above the floor.
  - The jam rule is unchanged. See `JELLYPOP-MVP.md`, "Maximum-depth rule".
- **Checks (before the commit, same code):**
  - 199/199 game checks pass on Rust and GDScript with identical output.
  - The lab, render, native, backend and collision suites pass, as do quick parity and a windowed run (screenshots in `SESSION-021-data/screens/`).
  - `scripts/physics/` and `rust/` are unchanged.
- **APKs built, not installed** (no phone was connected):
  - `build/jellypop-game-3293ee8-wt-depth-rule/apk/jellypop-game-release.apk` (sha256 `294737CC…F369C5`), plus the debug APK.
  - They were exported from the working tree at 22:11. The last code edit was at 21:54, so they contain the code committed in `4dd2152`.
  - The phone still has the `5182142` build.

## Next direction: construction puzzle (planned, nothing implemented)
The owner's goal:
- jellies stick to the walls **and a ceiling**;
- the player builds structures from them;
- filling the hex cells of a target polygon wins.

The plan is in `docs/architecture/CONSTRUCTION-PUZZLE-PLAN.md`:
- **Phase 1:** ceiling adhesion.
- **Phase 2:** target grid and win state, designed only.

**Phase 1 waits for the owner's answers** to the plan's §5:
1. A static-body ceiling at about y 100, or a solver change adding a top bound? The solvers have no ceiling today: `collision_solver.gd` and `boundary.rs` ignore the top of the bounds.
2. Measure ceiling flattening first, then add the pin window and cap (ceiling only)?
3. Ceiling in the current mode, or behind a puzzle-mode switch?

Main risk: unlimited permanent pinning would freeze a jelly's impact squash against the ceiling (plan §2.3).

## Next steps
1. **Owner:** answer the plan's §5; then implement Phase 1. The workflow is at the APPROVE step.
2. **Owner:** decide what to do with the branch (merge or fast-forward into `main`, or open a PR).
3. **Connect the M52** (unlocked, USB debugging on). Then install, launch and check logcat:
   `E:\Android\Sdk\platform-tools\adb.exe install -r build\jellypop-game-3293ee8-wt-depth-rule\apk\jellypop-game-release.apk`
4. **Owner playtest** with checklist G1–G20 (`docs/MANUAL-TEST-CHECKLIST.md`), especially G10 and G11 (the depth rule).
5. **Owner decisions from the playtest:**
   - tune `max_depth` and `floor_contact_tolerance` (see the known issues);
   - keep wall adhesion and the base-less open container?
   - do flattened small jellies need a remedy (`SESSION-019.md` §7)?

## Known issues (to decide, not fixed)
- **Near-floor wall jellies end most games.** Jellies that stick low on a wall, 2–52 px above the floor, count as hanging below the line. With random aim, games last 21 s on average and 7 of 8 ended by depth (`SESSION-021.md` §6.1, §7). A single shot never ends the game: the deepest single shot hangs at 695.
- **Straight shots block the launcher.** Shots within ±3° of vertical fall back onto the launch spot now that the wedge is gone; the bump and the jam rule handle it.
- **Line placement:** the depth line runs through the launcher pivot (y 716), and the floor is hidden behind the HUD's bottom bar.
- **Squashed small jellies** can stay flattened against a wall (`SESSION-019`).
- **Stale comment:** `wall_adhesion.gd` still mentions the launcher base as an example static body.
- **Exit warning:** an intermittent "ObjectDB instances leaked at exit" warning on windowed exits. It was already there before (`SESSION-020`).
- **Older gaps:**
  - no hands-on play;
  - no screen-lock test;
  - no other devices;
  - no release signing;
  - no iOS or native Web build.

## Gotchas
- **Build the native library first:** `pwsh rust/build.ps1`. Add `-Android -NdkHome E:\Android\Sdk\ndk\29.0.14206865` for the phone. The log line `SoftBodyWorld: physics backend = rust` confirms that Rust is in use.
- **APKs:** `pwsh tests/android/export_apk.ps1 -Kind game -OutDir <absolute empty folder> [-WorkingTree]`.
  - A relative `-OutDir` fails ("Target folder does not exist").
  - Without `-WorkingTree` it builds the last commit.
  - Keep the outputs under the ignored `build/`, and install with `adb install -r`.
- **Scratch scripts:** keep them out of `res://` or rename them to `.gd.txt`. Probe copies live in the `SESSION-0xx-data/` folders.
- **Test input:** pointer events at world y of about 770 or more (under the HUD's bottom bar) never reach the game, because the HUD takes them.
- **Physics tests:** `Vector2` is 32-bit. Hanging jellies bob for 6 s (small) to 20 s (tier 6) before they settle.
- **Solver changes:** change both implementations, then run parity, the backend tests and the collision suite.
- **adb on the M52 (1080x2400):** screen = world x 2.25, with a world y offset of about 213 px. The launcher is at about (540, 2030) and the pause button at (990, 81).
- **Godot path:** `E:\Godot_v4.7.2-stable_win64.exe` is a folder; use the `..._console.exe` inside it.
- **Tools:** `gh` is not installed. Open pull requests in the browser.
- **Docs:** LF line endings. Session reports are append-only.

## Machine and phone state
- **Toolchain:** Android NDK r29 in `E:\Android\Sdk\ndk\29.0.14206865`, plus the Rust target `aarch64-linux-android`.
- **Phone:**
  - `com.jellypop.rustgame.release` (from `5182142`);
  - `com.jellypop.rustbench.release`.
- **Not under git:** `rust/target`, `bin/windows`, `bin/android` and `build/`.
