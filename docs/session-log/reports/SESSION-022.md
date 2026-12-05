# SESSION-022: puzzle mode with a sticky ceiling; ceiling deformation measured

## 1. Session Metadata
- Session: 022
- Date: 2026-12-05
- Objective: Construction Puzzle Phase 1, steps 1 and 2. Build a separate puzzle mode with a static ceiling and unlimited ceiling adhesion, then measure how jellies deform when they stick to it. Stop before the attachment lifecycle.
- Starting branch / commit: `feature/wall-adhesion-depth-rule` / `28b2f10`. The working tree had the owner's uncommitted `HANDOVER.md` edit and untracked owner files.
- Ending commit: not committed (the owner asked for no commit, merge or push)
- Machine: Windows 11, RTX 3070, Godot 4.7.2; native library from the existing `bin/` build (Rust unchanged)

## 2. Objective and Scope
- **Owner decisions** (answers to `CONSTRUCTION-PUZZLE-PLAN.md` §5 and to the Phase 1 plan's questions):
  1. The ceiling is a static body at about y 100, configurable per level. Neither solver changes.
  2. Measure the deformation first with the existing unlimited pinning. Then build a ceiling-only lifecycle with a short pinning window and a configurable cap, choosing the pins closest to the first contact. Wall adhesion is not changed.
  3. The puzzle is a separate mode, and the existing game mode is kept unchanged. It has no menu or mode selector and records no best score. The max-depth and jam rules are configurable and both off in the first puzzle scene.
- **Authorised:**
  - step 1: ceiling body, puzzle scene, subclass, `PuzzleLevel`, ceiling renderer, unlimited ceiling adhesion;
  - step 2: the deformation probe on both backends.
  - Then **stop** and present the measurements.
- **Out of scope:** the attachment lifecycle (window and cap), the hex grid and objective tracker, any solver change, any wall adhesion change, commits.
- **Acceptance criteria (from the approved plan):**
  - `run_game_tests.gd` gives the same PASS/FAIL lines as SESSION-021 on both backends;
  - the puzzle tests pass on both backends with identical output;
  - `scripts/physics/` and `rust/` are unchanged;
  - the other suites and quick parity pass;
  - the probe reports tiers 0, 3 and 6 separately.
- The owner's goal for the lifecycle: jellies must keep their soft-body character while hanging, not merely stick.

## 3. Initial State
- **Static bodies:** the level had none since SESSION-021. `SoftBody2D.build_static_outline()` and both backends' static-body contacts were still in place; the 3293ee8 platforms had used them [V, code].
- **`WallAdhesion`:** skips particles whose inverse mass is already 0 and restores only its own pins. A second adhesion class can therefore coexist with it without changes [V, `wall_adhesion.gd` `apply()` and `_restore()`].
- **HUD, effects, launcher renderer, sound:** they type the game as `JellyPopGame`, so a subclass reuses them all [V, code].

## 4. Implementation Summary
- **`scripts/gameplay/jellypop_game.gd`: hooks only.**
  - New methods:
    - `_build_level()` (empty);
    - `_apply_attachments()` (wraps the `adhesion.apply` call, in the same place);
    - `attachment_pin_count()` (used by `is_hanging()`);
    - `_suspend_attachments()`, `_resume_attachments()`, `_forget_attachments()`, `_clear_attachments()`;
    - `_trajectory_blocked()` (the old inline wall/floor test);
    - `depth_rule_enabled()` (true).
  - Each base version does exactly what the code did before. The class doc comment says that modes add surfaces through these hooks.
- **`scripts/rendering/game_effects.gd`:** draws the depth line only when `game.depth_rule_enabled()`, which is always true in the game.
- **New `scripts/gameplay/puzzle_level.gd` (`PuzzleLevel`, Resource):**
  - ceiling on/off, `ceiling_y` 100 (the underside, i.e. the collision edge), `ceiling_thickness` 24;
  - ceiling adhesion on/off and its tolerance (1.5 px);
  - `depth_rule_enabled` and `jam_rule_enabled`, both false;
  - helpers `ceiling_rect()` and `ceiling_outline()`.
- **New `scripts/gameplay/ceiling_adhesion.gd` (`CeilingAdhesion`):** the same structure and API as `WallAdhesion`.
  - A particle with `p.y − r ≤ ceiling_y + tolerance` is pinned in place: inverse mass 0 and previous position = position, with no snap.
  - Rule: **unlimited** (every touching particle, every tick, permanent).
- **New `scripts/gameplay/jellypop_puzzle_game.gd` (`JellyPuzzleGame extends JellyPopGame`):**
  - builds the static ceiling once and keeps it in `static_bodies` / `ceiling_body`;
  - applies the ceiling after the walls, and adds the ceiling to the pin count, suspend, resume, forget and clear;
  - `clear_of_bounds()` also keeps merge results below the ceiling, and `_trajectory_blocked()` stops the aiming guide at it;
  - `_update_loss_timers()` honours the level's rule switches;
  - `_submit_best()` does nothing.
- **New `scripts/rendering/ceiling_renderer.gd` (`CeilingRenderer`):** draws the ceiling and the solid area above it.
- **New `scenes/main/jellypop_puzzle.tscn`:** the game scene's nodes, with the root script `JellyPuzzleGame`, a `Ceiling` node after `Level`, and `PuzzleLevel` as a sub-resource. The main scene is unchanged.
- **New `tests/run_puzzle_tests.gd`:** 79 checks (section 6), 95 after the lifecycle section was added (6.3).
- **New `tests/ceiling_probe.gd`:** the measuring tool (section 6.1).
- **Docs:**
  - `README.md`: the scene, the run command, the layout, the two test commands, and the game-test count corrected from 118 to 199;
  - `JELLYPOP-MVP.md`: a new "Puzzle mode" section and rows in the scripts table;
  - `CONSTRUCTION-PUZZLE-PLAN.md`: a dated status update at the top; the original proposal text is kept;
  - `BASELINE-STATUS.md`.
- **Separate small task:** `BASELINE-STATUS.md`'s committed/uncommitted wording for SESSION-019 to 021 was corrected (header, §0 rows, §3 row, §10 notes). Only the labels changed.
- **Not touched:**
  - `scripts/physics/`, `rust/` (`git diff --quiet` against HEAD: no change);
  - `wall_adhesion.gd`, `jellypop_config.gd`, `jellypop_level.gd`, `level_renderer.gd`, `run_game_tests.gd`;
  - the owner's `HANDOVER.md` edit and untracked files.

## 5. Architectural Decisions
### D-022-1: puzzle mode as a subclass with hooks
- Reuses the HUD, effects, launcher, sound, merges and Grip unchanged, because they all accept a `JellyPopGame`.
- **Alternatives:**
  - a mode flag inside `JellyPopGame` would mix puzzle state into the game;
  - composition through a separate mode object would need the same hooks plus plumbing.
- **Proof that the game is unchanged:** identical test output (section 6).

### D-022-2: ceiling adhesion as a separate class, not a generalised `WallAdhesion`
- The owner asked for no change to wall adhesion. `CeilingAdhesion` duplicates about 80 lines of bookkeeping; the duplication is deliberate.
- The two classes interlock only through "inverse mass 0 means skip".
- **Technical debt:** if both are kept, merge the bookkeeping later, behind a regression test.

### D-022-3: pin in place, no snap
- The ceiling underside is a row of particles, so it is scalloped.
- The solver has already resolved the contact, so a snap could only push a particle into the static body.
- Measured: no penetration in any scenario (section 6.1).

## 6. Verification and Testing
| Check | Command / method | Result | Evidence |
|---|---|---|---|
| Game tests, Rust | `run_game_tests.gd -- physics=rust` | PASS 199/199, exit 0; PASS/FAIL lines **identical** to `SESSION-021-data/game_tests_rust.txt` (`diff`) | console |
| Game tests, GDScript | same, `physics=gdscript` | PASS 199/199, exit 0; identical to `SESSION-021-data/game_tests_gdscript.txt` | console |
| Puzzle tests, Rust | `run_puzzle_tests.gd -- physics=rust` | PASS 79/79, exit 0 | `puzzle_tests_rust.txt` |
| Puzzle tests, GDScript | same, `physics=gdscript` | PASS 79/79, exit 0; PASS/FAIL/INFO lines identical to Rust | `puzzle_tests_gdscript.txt` |
| Lab | `run_tests.gd` | PASS, exit 0 | `regression.txt` |
| Render invalidation | `run_render_invalidation_tests.gd` | PASS, 108 | `regression.txt` |
| Native backend | `run_native_backend_tests.gd` | PASS, 57 (the ERROR lines are its deliberate argument-check cases) | `regression.txt` |
| Backend tests | `run_backend_tests.gd` | PASS, 31 | `regression.txt` |
| Collision suite, Rust and GDScript (full) | `run_collision_tests.gd -- physics=…` | PASS on both, exit 0, 0 FAIL lines | `regression.txt` |
| Editor load; main scene and puzzle scene, 300 frames headless | `--editor --quit`, `--quit-after 300` | PASS, exit 0, no script errors | `regression.txt` |
| Quick parity | `tests/parity/run_parity.ps1 -Quick` | PASS, exit 0: 52 scenarios, 0 structural mismatches, largest difference 4.441e-16; the negative control is detected | `parity_quick.txt` |
| Probe run 1 (unlimited and off), both backends | `ceiling_probe.gd` (first version) | Ran, exit 0; summary lines and all 36 per-run time series **identical** on both backends | `run1_unlimited_baseline/` |
| Windowed screenshots, Rust | `screens.gd.txt` (a copy run under `res://` and then deleted) | 5 screenshots inspected by eye: ceiling below the HUD bar, no depth line, the guide stops at the ceiling, tiers 0/3/6 hanging, the up1150 pancakes, a corner jelly | `screens/` |
| `scripts/physics/`, `rust/` unchanged | `git diff --stat` | No change | console |
| `cargo test`, full parity, device, hands-on play | — | NOT RUN (no solver change; nothing for the phone in this step) | — |

The puzzle tests cover:
- **Scene:** the main scene is still the game.
- **Ceiling body:** static, wall to wall, underside at 100, 24 thick, below the HUD bar, particle spacing within 1.6 radii, bit-identical after shots against it.
- **Straight shots (tiers 0, 3, 6):** each sticks, the masses are consistent, nothing ends up inside the ceiling, and the jelly counts as hanging.
- **20 s hang (tiers 0, 3, 6):** pinned particles bit-identical, no new pins, settled, area > 0.95.
- **Both top corners:** wall and ceiling pins, never on the same particle.
- **Jelly Grip:** exact mass restore while held; falls when released in the open; re-sticks when released against the ceiling; masses unchanged after two grabs.
- **Merge at the ceiling:** the result appears below the ceiling and the source records are dropped. Re-attachment is reported as INFO; see section 7.
- **A shot into a hung jelly:** the pins hold and the two jellies don't interpenetrate.
- **Walls and floor:** wall-only sticking below the ceiling; the floor is not sticky.
- **Ceiling adhesion switched off:** the jelly collides and falls away.
- **Loss rules off:** a blocked launcher and a pile deeper than max depth don't end the game.
- **Loss rules on:** a ceiling-hung jelly counts as hanging, its pile depth is its bottom edge, and depth and jam each end the game.
- **Geometry and restart:** merge clamp, aiming guide; restart keeps the ceiling and clears the records.
- **Save:** no best score is written.

### 6.1 Ceiling deformation with unlimited pinning
**Method** (`tests/ceiling_probe.gd`):
- The real puzzle scene, stepped at a fixed 1/60 s, gravity 1050, ceiling underside y 100, tolerance 1.5 px. Each run lasts 20 s, with x 240 as the centre line.
- **Scenarios:**
  - `shot0` and `shot10`: a launcher shot at 0° and 10°; this is how play reaches the ceiling.
  - `up400`, `up800`, `up1150`: spawned with the top edge 60 px under the ceiling, moving up at that speed. These are stress cases; 1150 is the launch-speed cap.
  - `hit`: `shot0`, then 3 s later a tier-1 shot straight up into it.
- **Measures:**
  - impact speed: centroid speed on the tick before the first pin;
  - area: polygon through the particle centres ÷ rest area;
  - h/w: bounds height ÷ width (1.0 for the rest circle; above 1 while it hangs and droops);
  - pins: how many ceiling pins exist on the contact tick and on each of the next ticks;
  - settle time: the last time the centroid speed exceeded 1 px/s;
  - edge stretch: current length ÷ rest length, largest and smallest edge;
  - ceiling overlap: the largest overlap of a jelly particle with a ceiling particle;
  - pinned drift: the largest move of a pinned particle while it is pinned.

**Results that hold in every scenario, on both backends with identical output:**
- every state stays finite;
- pinned drift is **0** (the pins hold exactly);
- ceiling overlap is at most **0.0000 px** (no penetration);
- centroid speed at 20 s is at most 0.01 px/s;
- every jelly settles within 0.2 to 8.9 s.

The tables below give pins as the number of the ring's particles pinned (12 for tier 0, 18 for tier 3, 24 for tier 6). "Arrival" is the ceiling pin count on the contact tick, then +1, +2, +3, +5 and +10 ticks after it. Area and h/w are given as the minimum over the run, then the value at 20 s.

**Tier 0 (radius 24, 12 particles)**

| Scenario | Impact px/s | Pins (arrival) | Area min / 20 s | h/w min / 20 s | Settle s | Edge stretch max / 20 s | Edge compress min |
|---|---|---|---|---|---|---|---|
| shot0 | 324 | 3 (1,3,3,3,3,3) | 0.977 / 1.000 | 0.663 / **1.011** | 3.0 | 1.103 / 1.027 | 0.944 |
| shot10 | 318 | 4 (1,3,3,4,4,4) | 0.991 / 0.996 | 0.748 / **0.874** | 4.9 | 1.124 / 1.064 | 0.967 |
| up400 | 194 | 3 (3,3,…) | 0.993 / 1.000 | 0.787 / **1.043** | 2.3 | 1.055 / 1.018 | 0.981 |
| up800 | 734 | 5 (3,5,5,…) | 0.943 / 0.989 | 0.499 / **0.721** | 0.8 | 1.215 / 1.142 | 0.900 |
| up1150 | 1102 | **7** (5,7,7,…) | 0.820 / **0.950** | 0.456 / **0.486** | 0.2 | 1.466 / **1.401** | **0.681** |
| hit | 324 | 3 → **5** after the hit | 0.936 / 0.988 | 0.528 / **0.723** | 4.2 | 1.201 / 1.102 | 0.943 |

**Tier 3 (radius 45, 18 particles)**

| Scenario | Impact px/s | Pins (arrival) | Area min / 20 s | h/w min / 20 s | Settle s | Edge stretch max / 20 s | Edge compress min |
|---|---|---|---|---|---|---|---|
| shot0 | 448 | 6 (2,4,6,6,…) | 0.989 / 0.997 | 0.679 / **0.871** | 2.5 | 1.104 / 1.068 | 0.953 |
| shot10 | 440 | 6 (2,4,5,6,…) | 0.990 / 0.997 | 0.716 / **0.890** | 6.4 | 1.133 / 1.065 | 0.923 |
| up400 | 194 | 4 (2,4,…) | 0.998 / 1.000 | 0.876 / **1.014** | 3.5 | 1.050 / 1.022 | 0.992 |
| up800 | 734 | 6 (2,6,…) | 0.982 / 0.996 | 0.570 / **0.867** | 2.2 | 1.172 / 1.082 | 0.943 |
| up1150 | 1102 | **8** (6,8,…) | 0.946 / 0.988 | 0.493 / **0.659** | 1.2 | 1.294 / 1.193 | 0.868 |
| hit | 448 | 6 (unchanged by the hit) | 0.986 / 0.997 | 0.628 / **0.871** | 7.4 | 1.104 / 1.068 | 0.953 |

**Tier 6 (radius 76, 24 particles)**

| Scenario | Impact px/s | Pins (arrival) | Area min / 20 s | h/w min / 20 s | Settle s | Edge stretch max / 20 s | Edge compress min |
|---|---|---|---|---|---|---|---|
| shot0 | 574 | 7 (3,5,7,7,…) | 0.991 / 0.998 | 0.746 / **0.935** | 3.1 | 1.118 / 1.072 | 0.968 |
| shot10 | 573 | 7 (3,5,7,…) | 0.993 / 0.999 | 0.757 / **0.937** | 8.9 | 1.140 / 1.065 | 0.895 |
| up400 | 194 | 5 (3,3,3,3,5,5) | 0.999 / 1.000 | 0.935 / **0.994** | 3.4 | 1.048 / 1.031 | 0.993 |
| up800 | 734 | 7 (3,5,7,…) | 0.991 / 0.998 | 0.688 / **0.935** | 3.1 | 1.140 / 1.074 | 0.932 |
| up1150 | 1102 | **9** (5,8,9,…) | 0.973 / 0.996 | 0.592 / **0.796** | 3.0 | 1.207 / 1.137 | 0.776 |
| hit | 574 | 7 (unchanged by the hit) | 0.991 / 0.998 | 0.746 / **0.935** | 6.3 | 1.118 / 1.072 | 0.968 |

**Reference: ceiling adhesion off** (same scenarios; the jelly bounces off the ceiling and rests on the floor or a wall):
- the impact squash is about as deep (h/w minimum 0.34 to 0.58) but **transient**;
- resting on the floor under gravity, h/w is 0.89 (tier 0), 0.91 (tier 3) and 0.95 (tier 6);
- at 20 s the edges are back to 1.007 to 1.013 of rest.
- These ranges exclude `shot10`: with adhesion off, that jelly bounces off the ceiling and sticks to the right wall.

So the lasting deformation in the unlimited table comes from pinning the squashed shape, not from the impact.

**Findings**
1. **Area is never the problem.** At 20 s the area is at least 0.95 of rest everywhere, and 0.988 or more everywhere except tier 0 at up1150. The **shape** is what freezes.
2. **Worst case: tier 0 at up1150.**
   - 7 of 12 particles are pinned (58% of the ring); h/w is 0.486 for good, a pancake (screenshot 4).
   - The pinned edges are held 40% stretched (1.401) and others compressed to 0.68, so the ring stays under permanent strain.
   - Next: tier 3 at up1150 (h/w 0.659, 8 of 18 pins), tier 0 at up800 (0.721) and tier 0 `hit` (0.723).
3. **Real play is milder, but not free of it.**
   - Launcher shots reach the ceiling at 318 to 574 px/s, which gives h/w 0.87 to 1.01 at 20 s.
   - Tier 3 shots and tier 0 at 10° keep a visibly flat top (0.87 to 0.89).
   - Grip can press a jelly harder against the ceiling than a shot does; that wasn't probed.
4. **The cause is pins collected during the squash.**
   - The final pin count is reached within 0 to 3 ticks of first contact in 16 of 18 runs. The exceptions are tier 6 up400 (+5 ticks) and tier 0 `hit`, where the hit 3 s later added 2 pins.
   - At 1102 px/s the jelly is already squashed on the contact tick (tier 0 h/w 0.677) and already has 5 pins. A window alone can't prevent this; **the cap decides**.
5. **Few central pins keep the shape.**
   - At 20 s, h/w is about 1.0 with up to 3 pins on tier 0 (25%), 4 on tier 3 (22%) and 5 on tier 6 (21%).
   - It drops to 0.87 or lower from 4 pins on tier 0 (33%) and 6 on tier 3 (33%). Tier 6 with 7 pins (29%) ends at 0.935.
   - Every jelly held with 3 to 5 pins (and settled; nothing tears or drifts).
   - **Caveat:** in these runs, fewer pins also means a slower impact, so pin count and impact speed are confounded. Only the capped runs can show the cap's effect at high speed.
6. **Late pins from pressure are the second mechanism** (tier 0 `hit`). Only a closed window prevents them.

### 6.2 Proposed lifecycle values (not implemented)
- **Window:** pins may be added only during the 2 ticks after first contact; after that no new pins.
- **Cap:** `max(3, round(0.2 × particle count))`: tier 0 → 3, tier 3 → 4, tier 6 → 5 (tiers 1/2/4/5 → 3/3/4/4). The pins are chosen closest to the first-contact point.
- **Acceptance**, to be checked with the same probe:
  - at 20 s, h/w ≥ 0.85 and area ≥ 0.95 in every scenario, including up1150;
  - the edge stretch at 20 s is clearly below the unlimited value;
  - pins ≤ cap; the jelly stays attached and settles; drift 0; no penetration;
  - identical results on both backends.
- These values are a proposal for the owner. If the cap still freezes the up1150 squash (the pins are recorded at squashed positions), the next option is the planned settled trim (plan §2.3).

### 6.3 Stage 2: capped attachment configurations compared (owner request, same day)
The owner asked for three things before any configuration becomes the default:
- resolve the penetration metric;
- confirm parity and the regression results;
- compare caps 3, 4 and 5 with a 3-tick window against unlimited pinning.

The rule chosen is not made the default (the owner approves that).

**Penetration metric.**
- The `-inf` values are a **measurement sentinel, not a physics result**, and they are **not backend-specific**.
- The first probe's helper returned `-INF` when no particle of the jelly was within 2 px of the ceiling, i.e. when there was nothing to measure.
- The run summary printed the maximum over the run, so it showed 0.0000. The 0.25 s time-series CSVs printed `-inf` on samples where the jelly was away from the ceiling.
- That happened in 18 of 18 `off` series and 9 of 18 `unlimited` series, **on both backends alike**, and the 36 Rust and GDScript series are byte-identical.
- The probe now says this explicitly:
  - each run reports the number of "near" ticks and the largest overlap over those ticks, or `none` if there was no near tick;
  - the series have a `near` column (0/1) and leave the overlap empty when not near.
- Result: every one of the 90 runs had near ticks (1151 to 1197 of 1200 for the attached configurations, and the `off` bounces), and the largest overlap is 0.0000 px in all of them (printed as −0.0000 or 0.0000). Contacts resolve exactly at touching distance, and nothing penetrates.

**Implementation (opt-in, default unchanged).**
- `CeilingAdhesion` gained `pin_cap` and `window_ticks`; `PuzzleLevel` gained `ceiling_pin_cap` and `ceiling_window_ticks`.
- Both default to 0, which runs the unchanged unlimited branch. The scene keeps the defaults.
- Lifecycle per jelly (class comment):
  - **opens** on the first tick with an unpinned, movable particle touching the ceiling. Contact point = the mean position of the touching particles on that tick, never moved afterwards;
  - while **open**, it pins touching particles nearest the contact point first (ties by index) until the cap is reached;
  - the window counts ticks from the opening tick inclusive (window 3 = the contact tick plus the 2 after it);
  - it **closes** at the cap or when the window ends;
  - it never unpins anything (no trim);
  - Grip's `suspend()` drops the record, so a release against the ceiling opens a fresh window.
- Wall adhesion, both solvers, and the unlimited rule are unchanged. Rerunning the unlimited and off configurations gives the same values in all 36 series (columns t, area, h/w, ceiling pins, wall pins, speed, stretch) as run 1.

**Parity:**
- probe run 2: 5 configurations × 3 tiers × 6 scenarios = 90 runs. The console output, `summary_*.csv` and all 90 time series are **identical** on Rust and GDScript;
- the puzzle tests (now 95 checks) and the game tests (199, identical to SESSION-021) were rerun on both backends after the change.

**Results** (`run2_caps/`, tables generated from `summary_rust.csv` in `comparison_tables.md`):

| Config (window 3) | Recovered* | Worst h/w at 20 s | Worst area at 20 s | Largest edge stretch at 20 s | Pins | Median / largest settle | Speed at 20 s, largest | Penetration | Pins drift |
|---|---|---|---|---|---|---|---|---|---|
| unlimited | 8/18 | 0.486 (t0 up1150) | 0.950 | 1.401 (t0 up1150) | 3–9 | 3.1 / 8.9 s | 0.010 px/s | none | 0 |
| **cap 3** | **18/18** | **0.997** (t0 up1150) | 0.995 | 1.064 (t0 shot10) | 3 | 7.7 / 14.1 s | 0.277 px/s | none | 0 |
| cap 4 | 16/18 | 0.872 (t0 up800) | 0.992 | 1.141 (t0 up800) | 3–4 | 6.0 / 14.3 s | 0.247 px/s | none | 0 |
| cap 5 | 16/18 | 0.721 (t0 up800) | 0.983 | 1.142 (t0 up800) | 3–5 | 6.0 / 11.9 s | 0.131 px/s | none | 0 |

*Recovered: h/w ≥ 0.90 and the largest edge stretch ≤ 1.10 at 20 s (a provisional criterion stated in the probe). All configurations stay attached (pins at 20 s = pins after the window), keep pins exactly in place, stay finite, and never penetrate.

Key rows (h/w at 20 s; minimum h/w during the impact in brackets):

| Tier, scenario | unlimited | cap 3 | cap 4 | cap 5 |
|---|---|---|---|---|
| t0 shot10 | 0.874 (0.748), 4 pins | 1.011 (0.751), 3 | 1.011, 3 | 1.011, 3 |
| t0 up800 | 0.721 (0.499), 5 | **1.007** (0.494), 3 | 0.872, 4 | 0.721, 5 |
| t0 up1150 | 0.486 (0.456), 7 | **0.997** (0.438), 3 | 0.893, 4 | 0.766, 5 |
| t0 hit | 0.723, 3 → 5 pins | 1.011, 3 → 3 | 1.011, 3 → 3 | 1.011, 3 → 3 |
| t3 shot0 | 0.871 (0.679), 6 | 1.049, 3 | 1.001, 4 | 0.977, 5 |
| t3 up1150 | 0.659 (0.493), 8 | 1.045 (0.470), 3 | 1.002, 4 | 0.970, 5 |
| t6 shot0 | 0.935 (0.746), 7 | 1.022, 3 | 1.007, 4 | 0.987, 5 |
| t6 up1150 | 0.796 (0.592), 9 | 1.021 (0.592), 3 | 1.004, 4 | 0.988, 5 |

**Pin selection.**
- The pins are the central touching particles, nearly symmetric about the contact point.
- Tier 0: cap 3 gives −9.9/0/+9.9 px (one perimeter edge apart).
- Tier 3, cap 4: −20.2/−6.7/+6.7/+20.3.
- Tier 6, cap 5: −34.6…+34.0, a 68.6 px span against 105–140 px unlimited.
- With an even cap on an odd touching set, the last pin falls on one side: tier 6 cap 4 at 0°, −17…+34; tier 3 cap 3 at up800, −6.3/+6.3/+19.5.
- All the pins of a capped jelly arrive within 1 or 2 ticks of contact (the arrival lists in `run2_caps/probe_rust.txt`). At 1102 px/s, tier 0 already has 3 to 5 touching particles on the contact tick, so cap 5 pins the impact patch in one tick and keeps its flat shape (0.766). The window matters less than the cap.

**Hit from below** (a tier-1 shot into the hung jelly at 3 s):
- With every cap the window is closed by then, so **no pins are added**. Unlimited adds 2 to tier 0 and freezes it at 0.723.
- The hit squashes the jelly (cap 3: h/w minimum 0.523 for tier 0, 0.726 for tier 3, 0.868 for tier 6). It is back above h/w 0.90 within 0.6 to 1.2 s of the hit (`rec` 3.57 to 4.20 s, absolute time).
- Every jelly settles: tier 0 in 2.7 s, tier 3 in 7.6 s (cap 3), tier 6 in 6.7 s (cap 3).
- The hitter never sticks: it bounces off and falls (hitter pins 0 in all 12 runs).

**The cost of fewer pins: longer swinging.**
- A jelly hanging from a short row of pins swings like a damped pendulum.
- In the slowest run (cap 3, tier 6, 10°) the peak speed per 2 s window falls 52 → 26 → 12 → 5.9 → 3.7 → 1.8 → 0.85 → 0.61 → 0.40 px/s. It roughly halves every 2 s while h/w stays constant at 1.025: a decaying swing, not a drift or an instability.
- Median settle time: unlimited 3.1 s, cap 3 7.7 s, caps 4 and 5 6.0 s. At 20 s the largest residual speed is 0.28 px/s (cap 3) against 0.01 (unlimited).
- The swing is wide enough to matter in play. In a screenshot (`screens/caps_*`), a tier-6 jelly placed 15 px from the right wall swung into it and stuck there with cap 3 and cap 5, but not with unlimited. The probe runs at x 240 never touch a wall.

**Reading against the owner's three goals:**
1. **Stays attached:** every configuration does. No pin ever moves, no state goes non-finite, nothing penetrates.
2. **Recovers its rounded shape:** only **cap 3** does in all 18 runs, including both 1102 px/s stress cases. Caps 4 and 5 fail tier 0 at 734 and 1102 px/s (h/w 0.72 to 0.89). In play (launcher shots, 318 to 574 px/s), caps 3, 4 and 5 all recover; unlimited doesn't for 3 of 6 shot runs (tier 0 at 10°, tier 3 at 0° and 10°).
3. **Stable when hit:** with every cap, the closed window stops the hit from adding pins, and the jelly is back above h/w 0.90 within about 1.2 s. Unlimited doesn't recover in the tier-0 case.
- **Trade-off:** fewer pins mean longer swinging (cap 3 is the longest, about 10 to 14 s for tiers 3 and 6) and a narrower anchor. A per-tier cap (for example 3 for small tiers and 4 for large ones) would shorten the swing of large tiers; tier 6 recovered with cap 4 in every scenario. That combination was not measured as such.
- **Not measured:** Grip-pressed squash, stacks hanging under hung jellies, impacts off the centre line, other window lengths, per-tier caps, real play.

**Tests.** `run_puzzle_tests.gd` gained a lifecycle section (16 checks):
- the default is unlimited;
- for caps 3, 4 and 5, a 1150 px/s impact gets exactly the cap, the window closes, the contact point is at the impact, and the pins hold for 20 s;
- a closed window adds no pins when the jelly is hit from below;
- Grip drops the record, and a release against the ceiling opens a fresh window.
- 95/95 on both backends, identical output.
- The pin-selection order is shown by the probe's pin offsets; the tests don't assert it.

### 6.4 Stage 3: tier-dependent pin caps (owner request, same day)
**Request:** validate the hypothesis (cap 3 for tiers 0–2 and cap 4 for tiers 3–6, window 3) against uniform cap 3 on all seven tiers. Scene defaults, wall adhesion, solvers, merges and the HUD were not to change.

**Implementation (opt-in, default unchanged):**
- `PuzzleLevel.ceiling_pin_caps_by_tier`: empty by default; the last entry covers higher tiers. Helper: `ceiling_pin_cap_for_tier()`.
- `CeilingAdhesion.set_body_pin_cap()` and `pin_cap_for()`: a per-body cap replaces `pin_cap`. It is dropped by `forget()`, `clear()` and when the body leaves the world.
- `JellyPuzzleGame.spawn_jelly()` gives a new jelly its tier's cap when the array is set.
- **Probe** (`ceiling_probe.gd`):
  - all 7 tiers; configurations `tiered` and `parity` (see below);
  - new scenarios: `shotm10`, `crowd` (three jellies side by side, tiers t, t+1, t+2), `nearwall` (15 px from the left wall, then pushed toward it from below at 3 s), `corner` (thrown into the top-left corner);
  - new measures: swing (peak-to-peak centroid x from contact + 1 s to + 6 s, and over 15–20 s), pin bias (mean pin offset from the contact point), wall-pin timing, finite state of every body, and crowd interpenetration and merges.
- **Tests:** the puzzle suite gained 9 checks (104 total): the default is empty, the tier mapping, each tier gets its cap at a 1150 px/s impact, restart drops the caps.
- **Not changed:** scene defaults (`jellypop_puzzle.tscn` untouched, unlimited pinning), `WallAdhesion`, both solvers, the game mode, merges, the HUD.

**Runs and parity:**
- **run 3:** `cap3` and `tiered`, 7 tiers × 10 scenarios = 140 runs;
- **run 4:** `parity`, 70 runs; it was added after run 3's finding, as supporting measurement only;
- Rust and GDScript: console, `summary_*.csv` and all 210 time series **identical**;
- run 3's `cap3` reproduces every compared field of the 18 matching run-2 runs;
- rerun on both backends: game tests 199/199 (identical to SESSION-021), puzzle tests 104/104 (identical).

**Main finding: the swing comes from pin symmetry, which depends on the ring's particle count, not on the cap size.**
- Jellies spawn unrotated:
  - tiers 0, 2, 4 and 6 (12, 16, 20, 24 particles) have a particle exactly at the top, so an **odd** cap pins symmetrically about the contact;
  - tiers 1, 3 and 5 (14, 18, 22) have two particles straddling the top, so an **even** cap is symmetric.
- An asymmetric pin set starts the jelly hanging off-centre, and it swings until it settles below its pins.
- Over the 112 non-wall runs of run 3, |pin bias| correlates with early swing (r = 0.61) and with settle time (r = 0.64):
  - bias < 1 px: median early swing 0.7 px, median settle 6.3 s (66 runs);
  - bias 4–8 px: 11.5 px and 11.1 s (39 runs).
- The hypothesis gives tiers 3 and 5 symmetric pins (cap 4) but makes tiers 4 and 6 asymmetric (bias 7–9 px). That is why it helped tiers 3 and 5 and hurt tiers 4 and 6.
- **Third configuration, `parity`:** cap 3 for tiers 0, 2, 4, 6 and cap 4 for tiers 1, 3, 5. It is symmetric in all 56 non-wall runs.

**Per tier, all 10 scenarios** (tables from `run3_tiered/summary_rust.csv` and `run4_parity/summary_rust.csv`; also `comparison_tiered.md`):

| Tier | Config | Cap | Recovered (of 10) | Symmetric pins (non-wall, of 8) | Worst h/w 20 s | Min area 20 s | Max stretch 20 s / during | Early swing x median / max, px | Settle median / max, s | Speed at 20 s max | Penetration max |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 0 | cap3 | 3 | 9 | 8 | 0.987 (nearwall) | 0.965 | 1.303 / 1.467 | 0.1 / 7.2 | 3.7 / 8.2 | 0.012 | -0.0000 |
| 0 | tiered | 3 | 9 | 8 | 0.987 (nearwall) | 0.965 | 1.303 / 1.467 | 0.1 / 7.2 | 3.7 / 8.2 | 0.012 | -0.0000 |
| 0 | parity | 3 | 9 | 8 | 0.987 (nearwall) | 0.965 | 1.303 / 1.467 | 0.1 / 7.2 | 3.7 / 8.2 | 0.012 | -0.0000 |
| 1 | cap3 | 3 | 9 | 0 | 1.006 (nearwall) | 0.987 | 1.184 / 1.386 | 8.8 / 14.2 | 9.4 / 11.3 | 0.066 | 0.0000 |
| 1 | tiered | 3 | 9 | 0 | 1.006 (nearwall) | 0.987 | 1.184 / 1.386 | 8.7 / 14.2 | 9.4 / 11.3 | 0.066 | 0.0000 |
| 1 | parity | 4 | 9 | 8 | 0.948 (nearwall) | 0.987 | 1.184 / 1.394 | 0.9 / 6.4 | 4.9 / 7.5 | 0.021 | 0.0000 |
| 2 | cap3 | 3 | 8 | 8 | 0.881 (nearwall) | 0.995 | 1.142 / 1.336 | 0.5 / 13.3 | 4.7 / 11.7 | 0.040 | 0.0932 |
| 2 | tiered | 3 | 8 | 8 | 0.881 (nearwall) | 0.995 | 1.142 / 1.336 | 0.5 / 13.3 | 6.1 / 11.7 | 0.069 | 0.0932 |
| 2 | parity | 3 | 8 | 8 | 0.881 (nearwall) | 0.995 | 1.142 / 1.336 | 0.5 / 13.3 | 6.0 / 11.7 | 0.056 | 0.0919 |
| 3 | cap3 | 3 | 9 | 0 | 0.895 (nearwall) | 0.996 | 1.113 / 1.282 | 12.4 / 23.5 | 10.9 / 14.0 | 0.136 | 0.0000 |
| 3 | tiered | 4 | 8 | 8 | 0.896 (nearwall) | 0.997 | 1.125 / 1.304 | 0.8 / 12.6 | 4.4 / 11.5 | 0.040 | 0.0000 |
| 3 | parity | 4 | 8 | 8 | 0.896 (nearwall) | 0.997 | 1.125 / 1.304 | 0.8 / 12.6 | 4.4 / 11.5 | 0.040 | 0.0000 |
| 4 | cap3 | 3 | 9 | 8 | 1.032 (up1150) | 0.999 | 1.110 / 1.244 | 1.0 / 17.9 | 7.5 / 13.5 | 0.220 | 0.0000 |
| 4 | tiered | 4 | 9 | 1 | 1.008 (up1150) | 0.998 | 1.114 / 1.250 | 11.5 / 26.2 | 11.1 / 13.5 | 0.152 | 0.0000 |
| 4 | parity | 3 | 9 | 8 | 1.032 (up1150) | 0.999 | 1.110 / 1.244 | 1.0 / 17.9 | 7.3 / 13.5 | 0.220 | 0.0000 |
| 5 | cap3 | 3 | 8 | 0 | 1.035 (up800) | 0.997 | 1.106 / 1.212 | 13.2 / 24.2 | 11.5 / 14.0 | 0.341 | 0.0000 |
| 5 | tiered | 4 | 9 | 8 | 1.004 (up1150) | 0.998 | 1.111 / 1.223 | 2.6 / 17.4 | 7.9 / 12.7 | 0.202 | 0.0000 |
| 5 | parity | 4 | 9 | 8 | 1.004 (up1150) | 0.998 | 1.111 / 1.223 | 2.6 / 17.4 | 7.9 / 12.7 | 0.202 | 0.0000 |
| 6 | cap3 | 3 | 9 | 8 | 1.021 (up1150) | 1.000 | 1.101 / 1.202 | 1.3 / 28.6 | 7.6 / 14.1 | 0.277 | 0.0000 |
| 6 | tiered | 4 | 9 | 1 | 1.004 (up1150) | 1.000 | 1.101 / 1.190 | 14.7 / 25.4 | 11.9 / 14.3 | 0.247 | 0.0000 |
| 6 | parity | 3 | 9 | 8 | 1.021 (up1150) | 1.000 | 1.101 / 1.202 | 1.1 / 28.6 | 7.3 / 14.1 | 0.277 | 0.0000 |

Aggregates over all 70 runs per configuration (non-wall = 56 runs without the nearwall and corner scenarios):

| Config | Recovered | Recovered, non-wall | Symmetric pins, non-wall | Early swing median / max | Settle median / max | Residual speed at 20 s, max | All attached / finite / pins held |
|---|---|---|---|---|---|---|---|
| cap3 | 61/70 | 56/56 | 32/56 | 8.5 / 28.6 px | 9.4 / 14.1 s | 0.341 px/s | True / True / True |
| tiered | 61/70 | 56/56 | 34/56 | 7.1 / 26.2 px | 8.4 / 14.3 s | 0.247 px/s | True / True / True |
| parity | 61/70 | 56/56 | 56/56 | 0.8 / 28.6 px | 6.3 / 14.1 s | 0.277 px/s | True / True / True |

**Recovery and shape.**
- All three configurations recover h/w ≥ 0.90 with stretch ≤ 1.10 in **all 56 non-wall runs**. They differ only in swing and orientation.
- Area at 20 s is at least 0.965 everywhere, and at least 0.987 outside the corner and near-wall cases.
- Tier 1 with cap 4 (`parity`) ends a little flatter: h/w 0.95–0.96 against 1.0–1.04 with cap 3, still recovered.

**Attachment and invariants.** In all 210 runs:
- the jelly stays attached;
- every pinned particle stays exactly in place (drift 0);
- every body in the world stays finite.

**Ceiling penetration.**
- It is 0.0000 px everywhere except one case: a **transient 0.09 px** overlap in tier 2's `crowd` run, in all three configurations.
- It doesn't appear in any 0.25 s sample, so it lasts less than a sample interval.
- That run is the one where neighbours squeeze the jelly sideways against the ceiling. It's below a tenth of a pixel and not visible.

**Hit from below.**
- In every configuration and tier the window is closed when the second jelly arrives, so **no pins are added**.
- h/w dips to 0.52–0.89 and recovers, and the jelly settles 2.7–9.7 s after the hit.
- The hitter never sticks (pins 0).

**Several jellies hanging together (`crowd`).**
- No interpenetration and no merges at 20 s in any run.
- All three stay attached; the probed one recovers (h/w 0.96–1.04).
- Neighbours pressed against a side wall pick up unlimited wall pins (8–10, for example the tier-6 neighbour in tier 5's crowd). That's wall adhesion, which is unchanged.

**Walls: the failures are the same in every configuration.**
- `corner`, all tiers:
  - wall adhesion takes 4 to 6 wall pins (unlimited, unchanged) and the ceiling only 1 to 4;
  - the jelly hangs elongated down the wall (h/w 1.09–1.86) with edges stretched 1.10–1.30, so it fails the stretch criterion;
  - tier 0 is the worst (1 ceiling pin, 6 wall pins, h/w 1.86).
- `nearwall`:
  - tier 2 is pushed into the wall by the second jelly at 3.2 s (3 wall pins, h/w 0.88);
  - tier 3 touches the wall during its own impact at 0.13 s (4 wall pins, h/w 0.90);
  - tier 5 with cap 3 collects 6 wall pins and ends elongated (1.17); with cap 4, 5 wall pins and h/w 1.01.
- None of these is fixed by the ceiling cap: the shape is decided by `WallAdhesion`'s unlimited pins, which this stage was not allowed to change.

**Angled shots (±10°): an open issue no cap fixes.**
- Sideways momentum at impact makes the jelly swing about its pins whatever their symmetry:
  - early swing up to 7 px for tier 0 and 13–29 px for tiers 2–6;
  - settling in 8–14 s with any of the three configurations.
- Unlimited pinning damped the same shots in 4.9–8.9 s (run 2), because a wide pin row resists rotation.
- In play most shots are angled, so a hanging jelly will usually swing for several seconds. Whether that is lively soft-body character or too long is a playtest question.
- Possible remedies, none implemented: extra damping for freshly attached jellies, a wider pin spacing for the same pin count.

**Visual check** (`screens/tiered_up1150_20s.png`, `tiered_angled_3s.png`, `tiered_angled_20s.png`; columns cap3 | tiered | parity; rows tiers 0–3, 4–5, 6):
- every tier is round in every configuration;
- the difference is the hanging orientation:
  - cap3: tiers 1, 3 and 5 hang tilted (faces rotated);
  - tiered: tiers 4 and 6 hang tilted;
  - parity: every tier hangs upright;
- tier 1 with cap 4 looks slightly flatter.

**Caveats:**
- The parity rule assumes the jelly reaches the ceiling about as it spawned (unrotated). A jelly that spins in flight, after a merge, or after Grip can present the other pattern, and then the "matched" cap is asymmetric. In these runs the ±10° shots kept their symmetry (bias < 1 px), but spinning jellies were not tested.
- A rule that picks a symmetric pin set from the touching pattern itself would not depend on rotation. That would be a code change to the selection rule, not done.
- Not measured: Grip-pressed squash, merges at the ceiling (their results fall, section 7), stacks hanging under hung jellies, real play.

### 6.5 Stage 4: rotation-independent anchor selection (owner request, same day)
**Request.** The 3/4/3/4/3/4/3 cap (6.4) assumes a jelly reaches the ceiling unrotated. The owner asked for a selection rule that picks a balanced anchor set from the particles actually touching, then a comparison with the per-tier rule at several rotations. The scope:
- the rule is opt-in;
- the existing configurations stay available;
- the 3-tick window is kept; no unpinning;
- Grip behaviour is kept;
- `WallAdhesion`, the solvers, the game mode, merges, the HUD and the scene defaults are unchanged.

#### 6.5.1 Design (written before the code)
**Particle geometry** (`SoftBody2D.build`: particle i at angle 360°·i/n plus the initial rotation; "up" is 270°):

| Tier | n | Ring radius px | Spacing s px | Angle between particles | s/2 | s/4 |
|---|---|---|---|---|---|---|
| 0 | 12 | 19.02 | 9.85 | 30.0° | 4.92 | 2.46 |
| 1 | 14 | 24.50 | 10.90 | 25.7° | 5.45 | 2.73 |
| 2 | 16 | 30.93 | 12.07 | 22.5° | 6.03 | 3.02 |
| 3 | 18 | 38.31 | 13.31 | 20.0° | 6.65 | 3.33 |
| 4 | 20 | 46.67 | 14.60 | 18.0° | 7.30 | 3.65 |
| 5 | 22 | 56.00 | 15.94 | 16.4° | 7.97 | 3.99 |
| 6 | 24 | 67.20 | 17.54 | 15.0° | 8.77 | 4.39 |

- **Which particle is on top:**
  - n divisible by 4 (tiers 0, 2, 4, 6) puts a particle exactly at the top when unrotated;
  - n ≡ 2 (mod 4) (tiers 1, 3, 5) puts two particles straddling it.
  - A rotation φ moves the nearest particle to a horizontal offset δ from the top, with |δ| ≤ s/2.
  - A fixed cap of 3 is symmetric when δ = 0 and worst (bias s/2) when δ = ±s/2. A fixed cap of 4 is the reverse.
  - So any fixed cap, per tier or not, has a worst-case bias of s/2 (4.9–8.8 px) at some rotation.
- **Reference point:**
  - The jelly hangs at rest with its centroid below the centre of its anchors, so the anchors should be balanced about the centroid.
  - The rule uses **x_ref = the jelly's centroid x on the opening tick**, the ceiling point directly above its centre.
  - The old contact point (the mean of the particles touching on the first tick) sits on whichever particle touched first. For a rotated ring that one is off-centre, so it is not used as the reference. The probe reports pin bias against both.
- **Candidates:** particles that pass the existing touch test and are either movable or already pinned to the ceiling by this record. Wall-pinned or otherwise immovable particles are not candidates.
- **Anchor set:** a run of ring-adjacent indices (i, i+1, …, i+k−1 mod n), all candidates, containing every existing ceiling pin (pins are never removed).
  - Runs keep the anchors compact, as nearest-first did. An arbitrary subset could balance better by spreading anchors apart, but it would hold the jelly at separated points with a free particle between them.
- **Selection,** on every tick of the open window (3 ticks from the opening tick inclusive): among all valid runs with min ≤ k ≤ max (3 and 4), pick the smallest imbalance |mean x(run) − x_ref|. Ties go to the smaller k, then to the lower start index.
  - If no valid run reaches min (fewer than 3 candidates yet), take the largest valid run, then the smallest imbalance.
  - The new members are pinned in place as before.
  - The window **closes** at max pins or when it runs out.
  - Determinism: the selection runs in GDScript on particle positions that are bit-identical on both backends, so comparing the imbalances exactly is deterministic.
- **Expected effect for an undeformed ring:**
  - the best run of 3 is centred on the nearest particle (imbalance |δ|), the best run of 4 straddles it (imbalance s/2 − |δ|);
  - so the rule picks 3 when |δ| ≤ s/4 and 4 otherwise;
  - worst-case bias **s/4** (2.5–4.4 px) instead of s/2, and 0 at both the "on top" and the "straddling" orientations;
  - the number of anchors (3 or 4) follows from the contact geometry, not from the tier.
- **Too few touching particles:**
  - With one or two touching on the opening tick, those are pinned immediately. For an undeformed ring they are the top-most particles, so they belong to the best run anyway.
  - Later window ticks extend the set.
  - If the window ends with fewer than 3, the jelly keeps 1 or 2 anchors (as with a cap).
  - Waiting for more contact before pinning was rejected: a jelly that rebounds within the window would not stick at all.
- **Trade-offs and limits:**
  - An early pin can't be undone. If the first touching particles are off-centre because the jelly arrived squashed or sliding, the best superset can still be biased.
  - Anchors are balanced about the centroid at contact, not about where the jelly will settle. An angled impact still carries sideways momentum, so angled shots will still swing (6.4).
  - 4 anchors on small tiers flatten them slightly (tier 1 h/w 0.95, 6.4).
  - Cost: O(n·4) per touching body per window tick, with no allocation.
- **Settings:**
  - `PuzzleLevel.ceiling_balanced_anchors` (false by default), `ceiling_anchor_min` = 3, `ceiling_anchor_max` = 4;
  - `CeilingAdhesion.balanced`, `anchor_min`, `anchor_max`;
  - when on, the rule replaces the cap and per-tier caps (anchor_max is the cap) and uses `window_ticks`.

#### 6.5.2 Implementation
- **`CeilingAdhesion`:**
  - `balanced`, `anchor_min` (3), `anchor_max` (4);
  - `_apply_balanced()`, which scans runs in place with no allocation;
  - `Attachment.reference_x` (the centroid x on the opening tick);
  - `anchor_imbalance()` and `reference_x()` for tests and probes.
  - The existing unlimited, capped and per-tier rules are unchanged and still selectable.
- **`PuzzleLevel`:** `ceiling_balanced_anchors` (false), `ceiling_anchor_min`, `ceiling_anchor_max`; `JellyPuzzleGame._build_level()` passes them on.
- **Probe:**
  - configurations `balanced` (3–4 anchors) and `balanced23` (2–3 anchors);
  - `rotations=`: degrees, or half / quarter of the tier's particle angle. The jelly is rebuilt rotated right after spawning, keeping its velocity;
  - `bias_ref` = the mean x of the ceiling pins minus the centroid x on the contact tick.
- **Tests:** a balanced-anchor section (20 checks):
  - default off;
  - tiers 0, 1 and 6 at their on-top and straddling rotations get 3 or 4 ring-adjacent anchors with imbalance < 0.05 px;
  - at a quarter particle angle the imbalance stays ≤ s/4 + 0.3 px (tier 0 measured 2.63 against s/4 = 2.46: the impact squash moves particles slightly);
  - per-tier caps are ignored while balanced; a later hit adds no anchors;
  - Grip releases the anchors, and a release against the ceiling makes a fresh balanced set.
  - Puzzle suite: 124/124 on both backends, identical output.
- **Not changed:** scene defaults (no new option set in `jellypop_puzzle.tscn`), `WallAdhesion`, both solvers, the game mode, merges, the HUD. The game tests are still identical to SESSION-021 on both backends.

#### 6.5.3 Runs and parity
- **Run 5:** `parity` (caps 3/4/3/4/3/4/3) and `balanced`, × 7 tiers × 7 scenarios (shot0, shot10, up400, up1150, hit, nearwall, corner) × 7 rotations (0°, 15°, 30°, 45°, 90°, quarter and half of the particle angle) = 686 runs (`run5_balanced/`).
- **Run 6:** `balanced23` for tier 0, 49 runs (`run6_tier0_23/`).
- **Tilt probe:** 42 runs (`tilt_probe.gd.txt`, `tilt_rust.txt`, `tilt_gdscript.txt`).
- Rust and GDScript: run 6 and the tilt probe are identical (console, summary, all 49 series; tilt lines). Run 5 is identical too: console output, `summary_*.csv` and all 686 time series (0 differ).
- The 0° rows of run 5 reproduce the 6.4 `parity` results for the shared scenarios.

#### 6.5.4 Results
Aggregates (7 tiers x 7 scenarios x 7 rotations = 343 runs per configuration; non-wall = shot0, shot10, up400, up1150, hit = 245 runs):

| Config | Recovered all / non-wall | abs(bias to centroid), non-wall: median / 95th pct / max | Anchors 3 / 4 / other | Early swing median / max (non-wall, no angled shot) | Settle median / max (same) | Angled shot (shot10) swing median / max, settle median / max | Penetration max | Pins held, finite, attached |
|---|---|---|---|---|---|---|---|---|
| parity | 292/343 / 245/245 | 2.89 / 7.64 / 10.53 px | 150 / 95 / 0 | 4.5 / 17.9 px | 8.1 / 13.0 s | 13.7 / 34.1 px, 12.4 / 14.7 s | -0.0000 | True, True, True |
| balanced | 279/343 / 230/245 | 0.38 / 3.61 / 4.34 px | 134 / 111 / 0 | 1.7 / 7.3 px | 6.9 / 10.6 s | 13.7 / 28.6 px, 11.9 / 14.1 s | -0.0000 | True, True, True |

Per tier (non-wall, straight impacts and hit: shot0, up400, up1150, hit; 7 rotations each = 28 runs):

| Tier | Config | abs(bias) median / max px | Anchors 3/4 | Early swing median / max px | Settle median / max s | Recovered | h/w 20 s min | Max stretch 20 s |
|---|---|---|---|---|---|---|---|---|
| 0 | parity | 2.69 / 4.98 | 28/0 | 3.9 / 7.1 | 6.7 / 8.4 | 28/28 | 0.997 | 1.060 |
| 0 | balanced | 0.00 / 2.63 | 13/15 | 0.1 / 4.0 | 3.0 / 7.4 | 16/28 | 0.873 | 1.116 |
| 1 | parity | 2.60 / 9.44 | 5/23 | 4.0 / 9.3 | 6.8 / 9.5 | 28/28 | 0.950 | 1.081 |
| 1 | balanced | 1.09 / 2.89 | 15/13 | 2.4 / 4.6 | 5.7 / 9.5 | 28/28 | 0.956 | 1.061 |
| 2 | parity | 2.90 / 6.13 | 28/0 | 5.3 / 12.8 | 7.9 / 11.1 | 28/28 | 1.022 | 1.060 |
| 2 | balanced | 0.21 / 2.98 | 14/14 | 0.9 / 6.5 | 6.7 / 9.3 | 28/28 | 0.995 | 1.060 |
| 3 | parity | 3.29 / 10.53 | 3/25 | 4.5 / 17.9 | 8.8 / 11.4 | 28/28 | 0.999 | 1.066 |
| 3 | balanced | 0.81 / 3.27 | 19/9 | 3.5 / 6.4 | 7.8 / 10.6 | 28/28 | 1.001 | 1.042 |
| 4 | parity | 3.54 / 7.27 | 28/0 | 5.7 / 11.9 | 9.4 / 13.0 | 28/28 | 1.032 | 1.040 |
| 4 | balanced | 1.27 / 3.57 | 15/13 | 1.6 / 6.4 | 7.7 / 9.6 | 28/28 | 1.007 | 1.040 |
| 5 | parity | 3.16 / 7.64 | 2/26 | 5.6 / 13.2 | 9.2 / 11.3 | 28/28 | 1.003 | 1.040 |
| 5 | balanced | 1.56 / 3.92 | 9/19 | 3.6 / 7.3 | 8.4 / 10.1 | 28/28 | 1.003 | 1.038 |
| 6 | parity | 0.00 / 8.76 | 28/0 | 0.8 / 14.6 | 7.3 / 12.3 | 28/28 | 1.021 | 1.030 |
| 6 | balanced | 0.00 / 4.34 | 23/5 | 0.8 / 5.9 | 7.3 / 10.1 | 28/28 | 1.006 | 1.032 |

By rotation (non-wall straight impacts and hit, all tiers; 28 runs per cell): abs(bias) median / max px, early swing median px

| Rotation | parity | balanced |
|---|---|---|
| 0 | 0.00 / 1.61, swing 0.1 | 0.00 / 1.61, swing 0.1 |
| 15 | 3.26 / 8.28, swing 5.0 | 1.48 / 3.27, swing 2.7 |
| 30 | 2.38 / 6.47, swing 4.2 | 1.60 / 3.61, swing 2.7 |
| 45 | 3.29 / 10.53, swing 4.7 | 0.79 / 3.92, swing 1.9 |
| 90 | 0.00 / 7.64, swing 0.2 | 0.00 / 1.08, swing 0.1 |
| quarter | 3.20 / 10.53, swing 5.3 | 2.94 / 4.34, swing 4.9 |
| half | 5.77 / 8.76, swing 9.0 | 0.03 / 1.63, swing 0.1 |

Walls (nearwall, corner; 49 runs each per configuration):

| Config | Scenario | Recovered | Wall pins median / max | Ceiling pins min-max | h/w 20 s range | Max stretch 20 s |
|---|---|---|---|---|---|---|
| parity | nearwall | 41/49 | 0 / 5 | 3-4 | 0.853-1.089 | 1.113 |
| parity | corner | 6/49 | 4 / 6 | 1-4 | 1.062-1.865 | 1.309 |
| balanced | nearwall | 40/49 | 0 / 5 | 3-4 | 0.811-1.089 | 1.113 |
| balanced | corner | 9/49 | 4 / 6 | 1-4 | 1.062-1.865 | 1.309 |

Hit from below (49 runs per configuration):
- parity: pins added after the hit: max 0; h/w min after the hit 0.522; settle after the hit median 5.8 / max 10.0 s; hitter pins max 0; recovered 49/49
- balanced: pins added after the hit: max 0; h/w min after the hit 0.522; settle after the hit median 5.2 / max 7.6 s; hitter pins max 0; recovered 45/49

Worst non-wall cases for balanced (largest abs bias):
- t6 up400@quarter: bias -4.34, anchors 4, offsets -26.4 -8.8 +8.8 +26.4, impact 193.7 px/s, h/w at contact 0.9978, swing 5.09
- t6 shot10@quarter: bias -4.18, anchors 4, offsets -34.6 -17.1 -0.1 +17.2, impact 572.7 px/s, h/w at contact 0.9732, swing 21.15
- t6 shot0@quarter: bias +3.94, anchors 3, offsets -17.8 -0.1 +17.9, impact 573.8 px/s, h/w at contact 0.9699, swing 5.58
- t6 hit@quarter: bias +3.94, anchors 3, offsets -17.8 -0.1 +17.9, impact 573.8 px/s, h/w at contact 0.9699, swing 5.58
- t5 shot10@quarter: bias +3.92, anchors 4, offsets -15.9 +0.3 +15.6 +31.7, impact 522.2 px/s, h/w at contact 0.9675, swing 13.67
- t5 shot0@45: bias -3.92, anchors 4, offsets -31.6 -15.9 +0.0 +15.9, impact 537.9 px/s, h/w at contact 1.0000, swing 6.71
- t5 hit@45: bias -3.92, anchors 4, offsets -31.6 -15.9 +0.0 +15.9, impact 537.9 px/s, h/w at contact 1.0000, swing 6.71
- t5 shot0@quarter: bias +3.91, anchors 4, offsets -15.9 +0.0 +15.9 +31.6, impact 537.9 px/s, h/w at contact 1.0000, swing 6.72

**Hanging tilt** (the change in body rotation 20 s after a 400 px/s impact, relative to spawn; `tilt_*.txt`):

| Tier | parity, quarter | parity, half | balanced, quarter | balanced, half |
|---|---|---|---|---|
| 0 | −7.7° (3) | **+12.5° (3)** | −7.7° (3) | 0.0° (4) |
| 1 | +7.1° (3) | 0.0° (3) | +7.1° (3) | 0.0° (3) |
| 2 | −6.4° (3) | **+8.2° (3)** | +3.4° (4) | 0.0° (4) |
| 3 | −3.5° (4) | 0.0° (3) | −3.5° (4) | 0.0° (3) |
| 4 | −4.8° (3) | **+7.3° (3)** | +3.6° (4) | 0.0° (4) |
| 5 | −3.4° (4) | 0.0° (3) | −3.4° (4) | 0.0° (3) |
| 6 | −4.1° (3) | **+6.4° (3)** | +2.9° (4) | 0.0° (4) |

(Anchor counts in brackets; at rotation 0 every tilt is ≤ 0.01° in both configurations.)
- At half the particle angle, the per-tier cap leaves tiers 0, 2, 4 and 6 permanently tilted by 6.4–12.5°. Balanced anchors leave none.
- At a quarter, the two rules tie (3 and 4 anchors are equally balanced) or balanced is better.

**Tier 0 with 4 anchors fails.**
- All 15 non-wall failures of `balanced` are tier 0 with 4 anchors (4 of its 12 particles): h/w 0.87–0.91 at 20 s, even after a gentle 324 px/s shot, while the per-tier cap's 3 anchors recover. Stage 2 saw the same with cap 4.
- Every other tier recovers 28/28 with balanced anchors, including tier 1 with 4 anchors (h/w ≥ 0.956).
- **Variant `balanced23` for tier 0** (2–3 anchors, run 6):

| Tier 0 (49 runs each) | Recovered all / non-wall | abs(bias) median / max | Anchors | Straight-impact swing median / max | Settle median / max | h/w 20 s min |
|---|---|---|---|---|---|---|
| parity (cap 3) | 42 / 35 of 35 | 2.75 / 5.21 px | 3 ×35 | 3.9 / 7.1 px | 6.7 / 8.4 s | 0.997 |
| balanced 3–4 | 24 / 20 of 35 | 0.00 / 3.00 px | 3 ×17, 4 ×18 | 0.1 / 4.0 px | 3.0 / 7.4 s | 0.873 |
| **balanced 2–3** | 42 / 35 of 35 | 0.00 / 2.33 px | 2 ×20, 3 ×15 | 0.1 / 5.6 px | 4.1 / 10.6 s | 0.997 |

- With 2 anchors, tier 0 hangs like a hinge. After an angled shot or a hit it swings 9.9–12.8 px and settles in 10.6–11.5 s, against at most 7.1 px and 8.4 s with the per-tier cap's 3 anchors.
- At rotation 0 (how shots and merge results arrive), 2–3 picks 3 anchors, the same as the per-tier cap.

**Walls.**
- Near-wall recovered 41 (parity) against 40 (balanced) of 49; corner 6 against 9.
- In 20 of the 98 wall runs the two rules end noticeably differently, because whether a hanging jelly touches the wall depends on its swing path:
  - balanced is better in 13 (for example tier 3 near the wall at 45°: 5 wall pins and h/w 1.04 against 4 wall pins and h/w 0.85; tier 4 near the wall: no wall pins against 5);
  - worse in 5 (three are tier 0 with 4 anchors, two are tier 2 touching the wall after a different swing);
  - 2 are ambiguous (tier 1 in the corner: lower stretch but more elongated).
- Corner and near-wall shapes stay dominated by `WallAdhesion`'s unlimited pins (4–6), which were out of scope.

**Hit from below.**
- No anchors are added in any of the 98 runs, and the hitter never sticks.
- After the hit the jelly settles faster with balanced anchors: median 5.2 s and max 7.6 s, against 5.8 s and 10.0 s.
- Balanced recovers 45/49: the 4 failures are tier 0 with 4 anchors.

**Invariants.** In all 735 runs of runs 5 and 6:
- every jelly stays attached;
- no pinned particle moves (drift 0);
- every body stays finite;
- the ceiling overlap is at most 0.0000 px (no penetration in these scenarios).

#### 6.5.5 Visual check
`screens/balanced_rot_half_3s.png`, `balanced_rot_half_20s.png`, `balanced_rot_quarter_20s.png`: columns are parity and balanced; rows are tiers 0–3, 4–5 and 6; every jelly is rotated by half or a quarter of its particle angle and driven up at 400 px/s.
- All jellies are round in both columns.
- The faces are drawn rotated with the body (a known, open art decision), so the build rotation itself tilts every face. The screenshots therefore can't show the hanging tilt measured above, and no outline difference between the columns is visible.
- The tilt table is the evidence for the orientation difference; the screenshots only confirm that nothing looks broken.

#### 6.5.6 Limitations
- The reference is the centroid at the opening tick. A jelly that slides or arrives squashed can make its first touching particles off-centre, and those pins can't be undone. The measured worst bias is 4.34 px (tier 6 at a quarter particle angle, ≈ s/4).
- The ±10° shots still swing 13.7 px (median) and up to 28.6 px with balanced anchors, against 34.1 px with the per-tier cap. That is momentum, not anchor balance, and no anchor rule fixes it (6.4).
- Rotations were applied by rebuilding the ring at spawn. A jelly spinning in flight, merge results and Grip releases weren't tested.
- Run 5 was one seed per case and x 240 only for the vertical impacts.

#### 6.5.7 Recommendation
- **Balanced anchors**, window 3, with the anchor range by tier: **2–3 for tier 0** and **3–4 for tiers 1–6**.
  - Measured as `balanced23` (tier 0, run 6) plus `balanced` (tiers 1–6, run 5).
  - It is the only rule tested whose anchors are balanced about the centre at every rotation: bias at most 2.3 px for tier 0 and about s/4 (≤ 4.4 px) for the others, against up to 10.5 px with the per-tier cap. It leaves no permanent hang tilt at the orientations where the cap tilts 6–12°.
  - It halves the straight-impact swing (median 1.7 against 4.5 px, max 7.3 against 17.9 px) and recovers as well as the per-tier cap once tier 0 is limited to 3 anchors.
- **Needs before it can become the default:** a per-tier anchor range (for example `ceiling_anchor_max_by_tier`), which was **not implemented** (the global range is all that exists). The combination is inferred from two runs, not run as one configuration.
- **Trade-off for the owner:** with 2 anchors, a rotated tier 0 swings longer after angled shots and hits (settle up to 11.5 s, against 8.4 s). The alternative for tier 0 is a fixed 3, which settles sooner but can hang tilted by up to 12.5°.
- Unrotated arrivals, which is how shots and merge results come in, behave identically under all these rules.

### 6.6 Stage 5: two-type building sandbox (owner request, same day)
**New objective (owner).** A gameplay experiment rather than more physics work: shoot two kinds of jellies into an enclosed box and see how large and interesting a structure can be built.
- Not to do: anchor optimisation, rotation independence, per-tier anchor ranges, solver or adhesion redesign, performance work.
- Not to touch: the original game mode, merge code and `WallAdhesion`.

**Inspected first** (code, not earlier notes):
- branch `feature/wall-adhesion-depth-rule` at `28b2f10`, the SESSION-022 work uncommitted;
- the box: walls and floor are the world bounds (`JellyPopLevel.BOUNDS`), the ceiling is the puzzle's static body at y 100;
- loss rules: max depth and jam were `PuzzleLevel` flags, both off; there is no danger line in the code since SESSION-021;
- merging runs every tick through `_resolve_merges()`; the safety cap was `JellyPopConfig.max_jellies` = 48;
- jelly colours came from the tier, in three places;
- backend: Rust when the library loads.

**What changed (sandbox behaviour is confined to puzzle mode):**
- **Jelly types** (`JellyPuzzleGame.JellyType`):
  - **Normal** (blue `#6fa8ff`): falls, collides with the box and other jellies, deforms, and never sticks.
  - **Clinger** (orange `#ffa23a`): the same, and sticks to the side walls and the ceiling, through the unchanged `WallAdhesion` and `CeilingAdhesion` (ceiling rule: the scene default, unlimited pinning).
  - The type is recorded per body at spawn (`_types`).
  - `_apply_attachments()` passes **only clinger bodies** to both adhesion passes, so a normal jelly can never be pinned.
  - The floor is not sticky for either type.
- **Choosing the type:**
  - a new puzzle-only `PuzzleControls` button, top centre over the HUD bar, shows "Normal (T)" or "Clinger (T)" in the type's colour; tapping it toggles;
  - the **T** key toggles too;
  - the next shot gets the selected type, and earlier jellies keep theirs;
  - the loaded jelly on the launcher, the HUD's NEXT preview and the shot flash use the selected type's colour, through a new `JellyPopGame.jelly_color(tier)` hook. In the game it returns the tier colour, as before.
  - Restart empties the box and selects Normal again.
- **Merging disabled:**
  - `JellyPuzzleGame._resolve_merges()` does nothing unless `PuzzleLevel.merging_enabled` (new, false) is set;
  - the merge code (`MergeRules`, `JellyPopGame._merge`) is untouched and still runs in the game;
  - consequences in the sandbox: no score, no combo, and no Jelly Grip charge (Grip is charged by merges, so it can't be used).
- **No game over:**
  - `_update_loss_timers()` keeps the depth and jam timers at 0, and `depth_rule_enabled()` returns false, so no depth line is drawn;
  - the `depth_rule_enabled` / `jam_rule_enabled` flags are removed from `PuzzleLevel` and the scene;
  - nothing else ends a puzzle game; Restart is in the pause menu (R key on desktop);
  - a covered launch spot still makes a shot bump the covering jelly (existing behaviour).
- **No 48 cap:** `PuzzleLevel.max_jellies` = 300 replaces the game's 48 in this mode only. It's a safety value; the measured limit is space (below). The puzzle uses its own duplicate of the config, so the game's value is unchanged.
- **Other:** `ceiling_probe.gd` now selects clinger jellies so its earlier measurements stay comparable.

**Files:**
- modified for the sandbox:
  - `scripts/gameplay/jellypop_puzzle_game.gd`, `scripts/gameplay/puzzle_level.gd`, `scenes/main/jellypop_puzzle.tscn`;
  - `scripts/gameplay/jellypop_game.gd` (the `jelly_color()` hook, used in `spawn_jelly`);
  - `scripts/rendering/launcher_renderer.gd`, `scripts/ui/game_hud.gd`, `scripts/rendering/game_effects.gd` (one colour line each, through the hook);
  - `tests/run_puzzle_tests.gd`, `tests/ceiling_probe.gd`;
- new: `scripts/ui/puzzle_controls.gd` (+ `.uid`);
- not touched: `WallAdhesion`, `CeilingAdhesion`, `scripts/physics/`, `rust/`, `scenes/main/jellypop_game.tscn`, `MergeRules`.

**Tests**:

| Check | Result |
|---|---|
| `run_puzzle_tests.gd`, Rust and GDScript | PASS 151/151 each, exit 0; PASS/FAIL/INFO lines identical |
| `run_game_tests.gd`, Rust and GDScript | PASS 199/199 each; PASS/FAIL lines **identical to SESSION-021**, so the game is unchanged |
| `run_tests.gd` (lab), render invalidation (108), backend (31) | PASS |
| Editor load; main scene and puzzle scene, 300 frames headless | exit 0, no errors, Rust backend |
| Windowed screenshots, Rust (`screens/sandbox_*.png`) | 5 inspected |
| Android export / device | NOT RUN: `adb devices` lists no device |
| Hands-on play | NOT RUN |

The new sandbox checks:
- **Types:**
  - restart selects normal;
  - each type spawns with its type and colour;
  - a normal jelly thrown at the wall slides to the floor with 0 pins; a clinger sticks (5 pins);
  - a normal jelly driven into the ceiling hits it, doesn't pass through, and falls with 0 pins; a clinger sticks (7 pins);
  - adhesion tracks only clinger bodies;
  - a normal shot hits a hung clinger without interpenetrating (the clinger's anchors hold), and a clinger dropped onto a normal jelly rests on it.
- **Selection:** the T key and the button each toggle; the launcher colour and the next shot follow; earlier jellies keep their type.
- **Merging:** a same-tier clinger shot into a hung clinger, and two normal same-tier jellies pushed together, don't merge (merges 0, score 0, both remain, no interpenetration).
- **No game over:** a blocked launcher for longer than the jam time, and a pile deeper than max depth, both keep the game playing with the timers at 0.
- **Many jellies:** with 60 jellies in the box a shot still spawns (61 live), and 61 piled jellies stay finite and inside the box.
- **Restart:** empties the box (only the ceiling remains), clears the records and selects normal.
- The ceiling, adhesion, Grip, opt-in rule and probe sections from 6.1–6.5 still pass (with clinger jellies).

**What the sandbox shows (headless series, fixed aim pattern, a shot every reload; INFO lines of the puzzle tests and the screenshot run):**

| Series (90 attempts) | Spawned | Bumped (launch spot covered) | Jellies inside another | Particles outside the box |
|---|---|---|---|---|
| alternating normal / clinger | 27 (13 clingers) | 63 | 0 | 0 |
| clinger only | 33 | 57 | 0 | 0 |
| normal only | 23 | 67 | 0 | 0 |

- **The practical limit is the launcher, not a cap or the physics.**
  - The launcher sits at the bottom of the box (pivot y 716, floor 770).
  - Normal jellies, and clingers that miss the walls, land on the floor around it. After about 20–33 jellies the pile covers the launch spot, and from then on every shot bumps the covering jelly instead of spawning.
  - The screenshots show the same: 19–27 jellies after 40 attempts, a two-row floor pile with the launcher inside it, and clingers along both walls and a few on the ceiling.
- **Clingers rarely reach the ceiling:** only shots within about ±12° of vertical get that high (SESSION-021 probe). Most clingers stick to the walls.
- Nothing broke in any series: no interpenetration, nothing outside the box, all finite.
- Performance was not measured, and no stutter is claimed or ruled out: these were headless and scripted runs.

**Known issues (not fixed; owner decisions):**
1. The launcher is buried by the pile after 20–33 jellies, which caps how big a structure can get. Possible directions: move the launcher, or let the player clear it. These are gameplay changes and weren't made.
2. Only near-vertical shots reach the ceiling.
3. Jelly Grip can't be charged (no merges).
4. The HUD still shows score 0, "BEST" from the main game's save, and the Grip bar (shared HUD, unchanged).
5. "Bump!" texts stack on top of each other when shots keep bumping.
6. One headless run failed to load the Rust library ("Failed to open `~jelly_physics.debug.dll`") while a parallel Godot process was importing; the retry loaded Rust normally. It looks like a file-copy collision between concurrent Godot processes on Windows, not a code problem.

## 7. Issues and Limitations
- **A merge at the ceiling drops the result** [V, puzzle tests INFO line and a diagnostic for tiers 0+0, 1+1 and 2+2].
  - The shared `merge_position()` places the result clear of the other jellies and below the ceiling: its top edge ends up 17 to 29 px under it.
  - The result keeps half the sources' mean velocity, about 0.5 px per substep (≈110 px/s) upward. It rises 3 to 9 px, never touches the ceiling, and falls to the floor, where it may land on the launch spot.
  - Not changed: it needs an owner decision (for example, placing a result of ceiling-attached sources against the ceiling). The test reports it as INFO and doesn't assert either way.
- **The HUD shows the main game's best score** ("BEST …") in puzzle mode. The HUD is shared and reads `game.best_score`, which is loaded from the shared save. Nothing is written.
- **Probe coverage:**
  - one x position (240), one seed;
  - no Grip-pressed squash, no stack pushing up from below beyond the single `hit`, no mixed corner squash;
  - 1150 px/s against the ceiling is a stress case, not a measured gameplay speed.
- **Angled shots swing for 8–14 s with any cap** (6.4). Wall and corner shapes are decided by the unchanged, unlimited wall adhesion (6.4).
- **Capped configurations swing longer** (6.3): median settle 6.0 to 7.7 s against 3.1 s unlimited, and a tier-6 jelly near a wall swung into it in a screenshot.
- **Duplicated bookkeeping** between `WallAdhesion` and `CeilingAdhesion` (D-022-2).
- **Process note:** the first screenshot run took `physics=rust` as its output folder (the script read the first user argument). The screenshots were moved into `SESSION-022-data/screens/`, the stray folder was removed, and the saved script now reads the last argument.

## 8. Git Checkpoint
- Committed on `feature/wall-adhesion-depth-rule` at the owner's request (2026-12-05), then fast-forwarded into local `main`. **Not pushed.**
- **Code:** the puzzle sandbox (scene, `JellyPuzzleGame`, `PuzzleLevel`, `CeilingAdhesion`, `CeilingRenderer`, `PuzzleControls`), the `JellyPopGame` hooks and the one-line colour changes in the launcher, HUD and effects.
- **Tests:** `run_puzzle_tests.gd`, `ceiling_probe.gd`.
- **Docs:** this report and `SESSION-022-data/` (summaries, console logs, scripts, screenshots), `BASELINE-STATUS.md`, `JELLYPOP-MVP.md`, `CONSTRUCTION-PUZZLE-PLAN.md`, `README.md`, and the owner's earlier `HANDOVER.md` edit.
- **Not committed:** the per-run time series of the probes (`SESSION-022-data/**/series/` and `run1_unlimited_baseline/probe_series/`, about 17 MB, 2,170 CSV files). The owner chose to keep them out of git; `.gitignore` covers them, and `tests/ceiling_probe.gd out=<dir>` regenerates them.
- **Owner files left untracked:** `session-info.md`, `export_presets.cfg`, `rust-migration.md`, `images/*`.

## 9. Next Steps
1. **Owner: hands-on play of the sandbox** (`res://scenes/main/jellypop_puzzle.tscn`, 6.6): what structures can be built with normal and clinger jellies, and how the buried launcher limits them (known issue 1).
2. **Owner, earlier and paused by the change of objective:** choose a configuration (6.3 to 6.5). All candidates are opt-in and not the default. 6.5 recommends **balanced anchors with 2–3 anchors for tier 0 and 3–4 for tiers 1–6, window 3**. That needs a small per-tier anchor-range setting, not yet implemented. The alternative is the per-tier cap 3/4/3/4/3/4/3 (6.4), which tilts rotated jellies.
2. After approval: make it the scene default (`PuzzleLevel.ceiling_pin_cap` and `ceiling_window_ticks`), and update the docs and tests. If the swinging matters, measure a per-tier cap, or a cap of 3 with more damping, before deciding.
3. **Owner decisions:**
   - the merge-at-ceiling behaviour;
   - whether the puzzle HUD should hide or separate the best score.
4. Still open from earlier sessions: install the SESSION-021 APK on the M52, the owner's playtest, merging the feature branch.

## 10. Session Summary
A separate puzzle scene now runs the game loop with a static, sticky ceiling at y 100. It uses hooks in `JellyPopGame` that leave the game's 199 test results unchanged on both backends, and 79 new puzzle checks pass on both. With the current unlimited pinning, jellies never fall, drift or penetrate. But a hard impact freezes the impact squash: the worst case is tier 0 at 1150 px/s, with h/w 0.49, 7 of 12 particles pinned and edges held 40% stretched, while ordinary shots end at h/w 0.87 to 1.01. The data points to a cap of about 20% of the ring and a 2-tick window, which is waiting for the owner's approval.
