# Construction puzzle: ceiling adhesion and target grid (plan)

**Status: proposal, not implemented.** Written 2026-12-04, after SESSION-021. Nothing here exists in the code yet. Phase 1 waits for the owner's approval of the open decisions (section 5). The code facts in section 1 were checked on the working tree of that date (SESSION-019 to 021 uncommitted).

**Status update, 2026-12-05 (SESSION-022).** The owner answered section 5: a static-body ceiling at about y 100, configurable per level; measure first, then a ceiling-only attachment window with a pin cap; a separate puzzle mode. Also decided: no menu, no best score in puzzle mode, max-depth and jam rules configurable and off in the first puzzle scene. **Implemented:** the puzzle scene and `JellyPuzzleGame`, `PuzzleLevel`, the static ceiling, its renderer, and ceiling adhesion with **unlimited** pinning; the deformation probe was run (`reports/SESSION-022.md`). **Not implemented:** the attachment window and cap (waiting for the owner's approval of the measurements), and all of Phase 2. Sections 1 to 5 below are the original proposal; section 1 describes the code before SESSION-022.

**Direction (owner brief):**
- The player shoots soft-body jellies upward.
- Jellies attach to the left wall, the right wall and the ceiling.
- The player builds structures from attached jellies and merges.
- A target shape holds a grid of hex cells; filling every required cell wins.
- Work in phases. No solver change, no power-ups, no unrelated features. Keep Rust/GDScript parity.

## 1. Current code (checked)
- **The solvers have no ceiling.**
  - GDScript `collision_solver.gd:73-124` (`resolve_bounds_with_response`, `project_bounds`) and Rust `rust/jelly_physics/src/boundary.rs:13-76` check only `min_x`, `max_x` and `max_y`.
  - The top of `JellyPopLevel.BOUNDS` (y −4000) is never used.
  - So a ceiling cannot be a world edge without changing both solvers.
- **Wall adhesion** (`scripts/gameplay/wall_adhesion.gd`, `apply()` lines 62-104):
  - After each step, a particle whose centre is within `tolerance` (0.5 px) of a wall-contact x is pinned: x is snapped (by at most 0.5 px), the inverse mass is set to 0, and the previous position is set equal to the position.
  - Pins are permanent and accumulate on every tick of contact, with no cap and no time window.
  - `suspend()` restores the recorded original masses exactly and drops the pins; `resume()` allows re-pinning wherever the jelly touches.
  - Records are per body and checked against `build_revision`.
- **Tests:** the "wall adhesion" sections of `tests/run_game_tests.gd`.
  - Coverage: both walls, pin consistency, no sliding (tiers 0/3/6), collision, merging, Grip suspend and re-pin, restart, and bit-identical results with adhesion on and off.
  - `is_hanging()` and `pile_depth()` (the max-depth rule, SESSION-021) count any jelly with at least one pin that is off the floor.

## 2. Phase 1: ceiling adhesion

### 2.1 The ceiling surface: a static body
- **Recommended:** a solid static rectangle spanning wall to wall, built with the existing `SoftBody2D.build_static_outline()`.
  - The removed platforms and launcher base were built the same way, so collision runs through the existing contact pipeline on both backends. No solver change.
  - Make it thick (24 px or more), so a particle moving at most one particle radius per substep never reaches its middle.
  - Keep it inside the bounds' x-range, so the bounds step never acts on it.
- **Rejected alternatives:**
  - An invisible sticky line with no collision. A particle crosses it by up to about 19 px per tick, and snapping it back would teleport and distort the jelly.
  - A top bound added to both solvers. Cleaner, but a solver change; it needs the owner's explicit approval.
- **Code it brings back:**
  - `JellyPopLevel.CEILING_Y` and `ceiling_outline()`, built in `_ready()`, so `JellyPopGame.static_bodies` returns.
  - `clear_of_bounds()` also clamps merge results below the ceiling. A flat full-width ceiling needs a clamp only.
  - `trajectory()` stops at the ceiling.
  - `LevelRenderer` draws it.
- **Height:** below the HUD top bar (about y 72), so about y 90–110, configurable.
  - Only shots within about ±12° of vertical reach y ≈ 100 (SESSION-021 angle probe).
  - The launch speed is capped by the integrator limit (about 1,190 px/s), so the ceiling height is the only lever. This shapes the puzzle.

### 2.2 Pinning at the ceiling: in place, no snap
- **Surface shape:** the ceiling's lower surface is a row of static particles (radius 6, at most 9.6 px apart), so it is scalloped. A jelly particle between two of them rests about 1 px higher.
- **Detection:** a particle touches the ceiling when `p.y − r ≤ ceiling_edge_y + ceiling_tolerance`, with the tolerance about 1.5 px.
- **Pinning:** keep the solver's position: inverse mass 0, previous position = position, no snap. A snap could push the particle into the static body.
- **Records:** store a surface code per pin (left, right, ceiling) in the existing per-body `pinned` byte array, for tests and debug drawing.
- **Walls unchanged:** the wall branch runs first and stays as it is. A regression test checks bit-identical results with the ceiling off.

### 2.3 Permanent flattening: the main risk
- **The problem:** a shot hits the ceiling moving up and squashes (the lab measured a minimum height of 0.47 of rest).
  - Pins accumulate on every tick of contact, so the whole contact patch at peak squash gets pinned. The pancake is then frozen for good.
  - Gravity hangs the rest of the ring from that flat strip. Shape matching is weak (0.015–0.02), so the jelly droops.
  - The walls already show a milder form: SESSION-019 found small jellies with 7–9 pins stuck at 0.74–0.88 of rest area.
- **Mitigation: an attachment lifecycle per surface.** Gameplay code only, using inverse-mass and position writes.
  - **Open:** the first contact with a surface opens a short window (about 2–3 ticks) during which pins on that surface may be added.
    - There is a cap per surface (about 25% of the ring, or 3–5 particles), filled closest to the first-contact point first.
    - The first contact comes before the squash develops, so the pins hold the un-squashed shape.
  - **Closed:** after the window, no new pins on that surface. Existing pins stay permanent, as now.
  - **Optional trim:** once settled (low relative velocity for N ticks), unpin all but the k central pins, so the freed particles round out.
- **Order of work:**
  1. Build the ceiling with the current unlimited pinning.
  2. Measure flattening with a probe: area and height/width over 20 s, tiers 0/3/6, straight shots.
  3. Add the lifecycle, and pick the window and cap from the data.
- **Scope:** the lifecycle applies to the ceiling by default. A switch can apply it to the walls later; wall behaviour only changes if the owner asks.

### 2.4 Corners
- A particle has one inverse mass, so it gets **at most one pin**. The wall check runs first: it snaps x by at most 0.5 px and leaves y.
- A corner jelly can collect pins on both surfaces, each with its own window and cap. That makes a stiff L-shaped anchor, which is acceptable for building.
- Tests check that no particle ends inside the ceiling body after a wall snap, and that the state stays finite.

### 2.5 Jelly Grip
- No new mechanism: `suspend()` already restores every pin whatever the surface, and `resume()` re-enables pinning.
- A released jelly gets a fresh attachment (a new window).
- To re-stick a jelly to the ceiling, the player releases it while pressing it against the ceiling. Gravity moves it only about 0.3 px on the release tick, which is inside the tolerance.
- While it is held, the grab presses it into the static ceiling, and ordinary collision stops it.

### 2.6 Existing rules
- **Max depth:** ceiling-hung jellies are pinned and off the floor, so they count as hanging. A structure growing down toward the launcher is caught by the rule.
- **Launcher jam:** unchanged.

### 2.7 Phase 1 tests
- **Ceiling body:** static, wall to wall, below the HUD bar, never moves (bit-identical over the whole run).
- **Straight shot sticks:** ceiling pins with inverse mass 0, positions within the tolerance, no particle inside the static body.
- **No falling:** pinned particles bit-identical over 20 s; the centre settles.
- **Deformation (tiers 0/3/6, maximum impact speed):** area ≥ 0.96 of rest, a height/width floor taken from the probe, pins ≤ the cap, no overstretched edge. Expected to fail before the lifecycle exists.
- **Corner (top-left and top-right):** pins on both surfaces, masses consistent, nothing inside the ceiling.
- **Grip:** exact mass restore; the jelly falls when released in the open; it re-sticks when released against the ceiling; the original masses don't drift.
- **Merge at the ceiling:** source records dropped, result clamped below the ceiling and re-attached.
- **Collision:** a shot hitting a ceiling-hung jelly leaves its anchors unmoved, deforms it and doesn't overlap it.
- **Regression:**
  - the floor is still not sticky;
  - every existing wall test passes unchanged;
  - with the ceiling off, wall-only scenarios are bit-identical to the current code;
  - the depth tests pass, with ceiling-hung jellies counting as hanging.
- **Parity:**
  - game tests identical on both backends;
  - quick parity (the solver is untouched);
  - a random-aim soak identical on both backends;
  - a windowed screenshot check.

## 3. Phase 2: target shape and hex grid (design only)

### 3.1 Modules
These stay separate from the solver and from `JellyRenderer`.
- **`TargetShape` (Resource):** simple polygon, hex size and orientation, the "required cell" rule, coverage threshold, fill and unfill times, and an optional filter on covering jellies.
- **`HexGrid` (RefCounted):** built once at level load.
  - It clips the hex lattice to the polygon. A cell is required if about 80% or more of its area is inside; `Geometry2D.intersect_polygons` is acceptable at load time.
  - It stores cell centres, bounding boxes and precomputed sample points in packed arrays.
- **`ObjectiveTracker` (RefCounted):**
  - Reads `body.positions`, `aabb` and `particle_radius` only, and never writes physics state.
  - Keeps per-cell coverage, timers and states.
  - Emits `cell_filled`, `cell_cleared` and `all_filled`.
- **`TargetRenderer` (Node2D):** draws unfilled and filled cells, reading the tracker only.

### 3.2 Coverage from jelly geometry
- **Geometry:** the jelly's collision shape, i.e. the particle-centre ring inflated by the particle radius. The bare centre ring would undercount by 5–9 px, a large share of a cell about 30 px across.
- **Method: fixed sample points per cell** (19 or 37, hex pattern, precomputed).
  - A sample is covered if it is inside some jelly's ring, or within one particle radius of one of its edges.
  - Coverage = covered samples ÷ samples.
  - Properties: several jellies covering one cell are counted once, results are deterministic on both backends, and nothing is allocated (packed arrays are only read, so nothing is copied).
- **Broad phase:** jelly AABB → axial coordinate range → candidate cells. Only those pairs are tested.
- **Cost and scheduling:** about 60 cells × 19 samples × ~2 candidate jellies × ~20 edges.
  - Evaluate every 3rd tick (20 Hz), or a rotating third of the cells each tick.
  - Advance the timers by simulated time, so tests stay deterministic.
- **Rejected:** exact polygon intersection each frame. `intersect_polygons` allocates on every call, overlapping jellies are double-counted, and building the union is costly.

### 3.3 Brief contact must not fill a cell
- **Hysteresis per cell:**
  - A cell fills when coverage ≥ the threshold (about 0.6) holds for `fill_time` (about 0.5 s).
  - It clears when coverage < threshold − 0.1 holds for `unfill_time`.
- A jelly in flight crosses a cell in under 0.1 s, so it never fills one.
- **Optional filter:** only pinned jellies, or jellies slower than a threshold, contribute coverage.

### 3.4 Win state
- **Additions:** `State.WON` and a `won` signal.
- **Update:** in `_on_world_stepped`, update the tracker after adhesion and merges.
- **Winning:** when every required cell is filled, and stays filled for a short `win_hold`, the game:
  - pauses the world and ends Grip;
  - saves the score;
  - shows a HUD overlay with the same Restart path as game over.
- **Precedence:** if a win and a loss land on the same tick, the win counts.
- Pause and resume ignore the new state, as they do for game over.

### 3.5 Loss rules in puzzle mode
- Make them per-level options.
- **Launcher jam:** keep it. A buried launcher still means the player can't act.
- **Max depth:** fits a structure growing down, but must be validated against the target. Level load rejects a level whose `max_depth` lies above the lowest required cell plus a margin, because it can't be won.
- **A shot limit** would be a new feature; it is listed as an open question only.

## 4. Answers to the brief's design questions
1. **Corners:** at most one pin per particle, wall first (x snap ≤ 0.5 px), the ceiling pinned in place; each surface has its own window and cap (2.4).
2. **Grip on a ceiling jelly:** the existing suspend and resume; it re-sticks when released while pressed against the ceiling (2.5).
3. **Permanent deformation:** an attachment window plus a pin cap, and an optional settled trim. Measure first, then tune (2.3).
4. **Hex coverage:** fixed sample points tested against the inflated particle ring, with an AABB broad phase, no allocation, at 20 Hz (3.2).
5. **Brief contact:** time hysteresis per cell, plus an optional pinned or slow filter (3.3).
6. **Win state:** `State.WON` with the same pause and restart path as game over; the win takes precedence on a tie (3.4).
7. **Max depth and jam in puzzle mode:** per-level options; jam kept; max depth validated against the target (3.5).

## 5. Open decisions (needed before Phase 1)
1. Ceiling as a static body at about y 100 (configurable), or a solver change adding a top bound?
2. Measure the flattening first, then add the window-and-cap lifecycle for the ceiling only?
3. Ceiling in the current game mode, or behind a separate puzzle-mode switch from the start?
