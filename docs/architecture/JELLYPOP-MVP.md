# JellyPop MVP: gameplay architecture

The first playable game loop, built on the existing soft-body world (SESSION-017). The physics solver (GDScript reference and Rust port) is **unchanged**; the game is a layer on top of `SoftBodyWorld`.

Loop: aim → shoot → collide → merge → combo → Jelly Grip → rearrange → chain merge.

## Scene

`scenes/main/jellypop_game.tscn` (the project's main scene):

```
JellyPopGame (Node2D, scripts/gameplay/jellypop_game.gd)
├─ Camera2D            fitted by the game to any screen shape
├─ World               SoftBodyWorld, backend AUTO (Rust when the library is built)
├─ Level               LevelRenderer: background, walls, floor
├─ Jellies             one jelly.tscn (JellyController + JellyRenderer) per live jelly
├─ Launcher            LauncherRenderer: barrel, loaded jelly, aiming guide, jam warning
├─ Effects             GameEffects: merge rings, score pop-ups, maximum-depth line, grip highlight
├─ Sfx                 GameSfx: background music (sound/) and synthesised effects
└─ UI (CanvasLayer)
   └─ Hud              GameHud: score, best, combo, next, grip meter/button, pause, overlays
```

The Jelly Lab (`scenes/main/jelly_lab.tscn`) is unchanged and still runs by path.

## Scripts

| Script | Role |
|---|---|
| `gameplay/jellypop_game.gd` | `JellyPopGame`: state machine (playing, paused, game over), launcher, merges, scoring, combo, Jelly Grip dragging, depth and jam game-over rules, restart, input |
| `gameplay/jelly_tiers.gd` | `JellyTiers`: the only tier definition (name, colour, radius, particle count, mass, firmness, score, eye size, one shared `SoftBodyParams` per tier) |
| `gameplay/jellypop_config.gd` | `JellyPopConfig` Resource: every tunable of the loop (gravity, launch, merging, combo, grip, game over (max depth, jam), limits) |
| `gameplay/jellypop_level.gd` | `JellyPopLevel`: bounds (walls and floor), the open top (`CONTAINER_TOP_Y`, the zero of depth), launcher position, launch point |
| `gameplay/merge_rules.gd` | `MergeRules`: pure merge selection (same tier, touching, old enough, not merging, one merge per jelly, spawn order) |
| `gameplay/combo_tracker.gd` | `ComboTracker`: consecutive merges within a time window |
| `gameplay/jelly_grip.gd` | `JellyGrip`: charge, ready, active, duration and drag count |
| `gameplay/save_data.gd` | `SaveData`: best score and the sound setting in `user://jellypop_save.cfg` (ConfigFile) |
| `gameplay/jelly_controller.gd` | Gains `tier`, `jelly_id`, `age`, `merging` (unused by the lab) |
| `rendering/level_renderer.gd`, `launcher_renderer.gd`, `game_effects.gd`, `jelly_icon.gd` | Drawing only; read game state |
| `gameplay/jellypop_puzzle_game.gd`, `puzzle_level.gd`, `ceiling_adhesion.gd`, `rendering/ceiling_renderer.gd` | Puzzle mode (in development, SESSION-022); see "Puzzle mode" below |
| `audio/game_sfx.gd` | Background music from `sound/` and sine-sweep effects synthesised at start-up; throttles repeats; honours the sound setting; silent in headless runs |
| `ui/game_hud.gd` | Interface, built in code, anchored to the screen edges |

## Physics integration

**Timing.** `SoftBodyWorld.step()` now emits `stepped(dt)` after the solver finishes. `JellyPopGame._on_world_stepped()` advances everything that depends on simulated time (reload, jelly ages, combo window, grip timer, depth and jam timers) and applies merges. Bodies are therefore only added or removed between steps, never while the solver runs, and tests can drive the game deterministically by calling `world.step()`.

**Level: an open container with no static body (since SESSION-021).** Left wall, right wall and floor are the edges of `SoftBodyWorld.bounds` (x = 14 and 466, y = 770); the top is open (the bounds reach up to y = −4000 so high shots fall back in). The internal shelves and lips were removed in SESSION-020, and the launcher base (a static wedge on the floor, the last static body) in SESSION-021: `launcher_outline()`, `static_outlines()`, `STATIC_PARTICLE_RADIUS`, `JellyPopGame.static_bodies` and the base drawing are gone, and merge results are only kept inside the walls and above the floor (`clear_of_bounds`). The launcher is drawn by `LauncherRenderer` at `JellyPopLevel.LAUNCHER_TOP` (240, 716) and does not collide; shots start at `launch_point(r)` = (240, 712 − r). A jelly that falls straight down lands on the floor under the launch spot and is handled by the jam rule and the bump. Gravity and launch speed were tuned for the platform level and are unchanged.

**Static bodies (none in the level now).** `SoftBody2D.build_static_outline(outline, particle_radius)` still exists in the physics layer: it builds a closed ring of particles with every inverse mass 0 (`is_static = true`), which both solvers treat as immovable. The game used it for the platforms (SESSION-017 to 019) and the launcher base (to SESSION-020). A static ring must be thick enough that a jelly particle pushed into it (at most one particle radius per substep) never reaches the middle, where penetration recovery would push it out of the far side.

**Tiers.** Each tier has its own `SoftBodyParams` (radius, particle count, mass, firmness). The particle count grows with size so the particle radius stays 5 to 9 px. The integrator clamps a particle to one particle radius per substep, which caps the smallest tier at about 1,195 px/s; the launch speed (1,150 px/s) stays below it (asserted by a test). Game gravity is 1,050 px/s² (the lab uses 1,400), chosen so shots reached the old upper shelves; unchanged in the open container.

**Shots and bumps** set a velocity with `SoftBody2D.set_step_velocity()`; nothing is teleported. A jelly is never spawned on top of another: if the launch spot is covered, the shot bumps the covering jelly instead and the loaded jelly stays.

**Merges.** `MergeRules.find_pairs()` picks pairs after each step: same tier; both at least `merge_cooldown` (0.12 s) old and not already merging; some particle of one within 1.25 × (ra + rb) of a particle of the other. Pairs are formed greedily in spawn order, each jelly at most once. For each pair the game marks both `merging`, removes both bodies, and (unless they were the top tier, which pops for a bonus) spawns the next tier as a new soft body. Its position is the candidate (midpoint, toward each source, or up to 0.75 radius above the midpoint) with the least circle overlap with the remaining jellies, kept inside the walls and above the floor (`merge_position`, `clear_of_bounds`). It keeps half the sources' mean velocity. A merge result is younger than the cooldown, so it can chain only on a later step: no recursion, no duplicate bodies.

**Score** = tier score × (1 + 0.5 × (combo − 1)). **Combo**: a merge within 2 s of the previous one extends it. **Grip charge** per merge: 12, plus 6 per combo level above 1 (counted up to 4 levels).

**Jelly Grip** uses the world's existing `GrabConstraint` (displacement-limited, see `grab_constraint.gd`). Each step the target is kept within 1.6 radii of the jelly's centre (`_update_grip_target`), so the jelly is pulled toward the pointer and collides on the way instead of being stretched across the level. Collisions stay on for every body. It lasts 8 s or 3 drags, whichever ends first. Shooting is off while it is active.

**Game over** when (a) the hanging pile is deeper than `max_depth` for 3 s (`depth_time`), or (b) the launch spot stays covered for 4 s (`jam_time`; the floor around the launcher is full). When a condition clears, its timer drains at twice real time (`timer_recovery_rate`) instead of resetting at once, so a single brief visit never ends the game but repeated visits or bump spam add up. Game over pauses the world, ends Jelly Grip and blocks input; restart removes every jelly body and resets score, combo, grip, timers and the launcher queue.

**Maximum-depth rule (SESSION-021, replaces the danger line).** World y grows downward. Depth is measured from the open top of the container, `JellyPopLevel.CONTAINER_TOP_Y` = world y 0 (the top edge of the 480 × 854 design view): `depth_of(y) = y − 0`.
- *The hanging pile* (`JellyPopGame.is_hanging`) is every jelly that has at least one particle pinned to a side wall by wall adhesion and whose bottom edge is more than `floor_contact_tolerance` (1 px) above the floor (`aabb.end.y < 769`). Jellies in flight, resting on the floor (also in a floor corner, where they are pinned), and a jelly held by Jelly Grip (its pins are suspended) are not part of it. With gravity pulling down, every jelly not stuck to a wall ends on the floor, so counting floor jellies would end the game at once; a covered launcher is the jam rule's job.
- *Pile depth* (`pile_depth()`) is the largest `depth_of(body.aabb.end.y)` over the hanging pile: the lowest particle centre plus the particle radius, i.e. the jelly's real collision edge, not its centre. −1 when nothing hangs.
- *Too deep* (`pile_too_deep()`) when pile depth is strictly greater than `JellyPopConfig.max_depth`. Default 716 px, the launcher's height: the pile may not hang below the launcher. The deepest a single shot into an empty container hangs is 695 (tier 2 at 78°; SESSION-021 probe), so no single shot ends the game.
- The line is drawn at world y `CONTAINER_TOP_Y + max_depth` (dashed red); the band below it lights up while the timer runs, and the HUD shows "TOO DEEP!" (or "LAUNCHER BLOCKED!" when the jam timer is further along).
- Measured (SESSION-021, random aim −78° to 78°, no Grip, 3 min): at 716, 8 games, 7 ended by depth and 1 by jam, mean 21 s. The culprits are jellies stuck low on a wall 2 to 52 px above the floor. At 640 and 560 every game ended by depth within about 4 to 5 s on average, because wide shots alone hang at depth 545 to 695.

## Wall adhesion (experiment, SESSION-019)

Every jelly sticks to the left and right container walls (`SoftBodyWorld.bounds`, x = 14 and 466). The floor is not sticky (the platforms, lips and launcher base that SESSION-019 and 020 also tested as non-sticky were removed in SESSION-020 and 021). Switch: `JellyPopConfig.wall_adhesion_enabled` (on), tolerance `wall_adhesion_tolerance` (0.5 px). Code: `scripts/gameplay/wall_adhesion.gd`, called from `_on_world_stepped()`. **No solver code changed** in either backend.

- **Pinning.** After each step, before merges, `WallAdhesion.apply()` looks at every particle of every jelly. A particle whose centre is within the tolerance of its wall-contact position (`bounds.position.x + r` or `bounds.end.x − r`, with r the body's particle radius) gets inverse mass 0, its centre is set exactly to that x (a move of at most 0.5 px), and its previous position is set to the same point (no velocity). The solvers already treat inverse mass 0 as immovable everywhere (see Physics integration), and the Rust backend uploads `inv_masses` every tick, so both backends behave identically. Only the touching particles are pinned (4 to 7 per jelly in the tests); the rest of the ring hangs from them and deforms normally. Other jellies yield fully against pinned particles, as against a static body.
- **Merge results are not pinned before their first step.** They are spawned after the pass, so a merge result overlapping a wall is never fixed in place before the solver has projected it.
- **Permanent while the jelly lives.** Pins are dropped with the body: `forget()` on removal (merge, despawn), `clear()` on restart, and automatically when a body leaves the world or is rebuilt (`build_revision` changes).
- **Original masses.** Before a body's first pin, its whole `inv_masses` array is copied; restoring always copies back from that record, so nothing is recomputed or accumulated.
- **Jelly Grip.** The grab constraint moves particles whatever their inverse mass, so pinning a held jelly would leave particles frozen wherever the grab put them. Pressing on a jelly with Grip (`_begin_grip_drag`) calls `suspend()`: every pinned particle gets its original inverse mass back, the pins are forgotten, and the body is skipped while held. `_end_grip_drag` calls `resume()`; the next pass pins it again wherever it then touches a wall.
- **Measured behaviour** (SESSION-019): pinned particles never move (bit-identical over 19 s); a hanging jelly bobs 1 to 4 px for about 6 s, then its centre stays within 0.01 px (10 to 30 s). A small jelly pressed flat against a wall by others can collect up to 7 to 9 pins and then stays somewhat flattened (area 0.74 to 0.88 of rest), because the pins are permanent. See `reports/SESSION-019.md`.

## Puzzle mode (in development, SESSION-022)

Construction Puzzle Phase 1 (plan: `CONSTRUCTION-PUZZLE-PLAN.md`). Scene `scenes/main/jellypop_puzzle.tscn`, a copy of the game scene whose root runs `JellyPuzzleGame` (extends `JellyPopGame`) and which adds a `Ceiling` node (`CeilingRenderer`). The main scene is unchanged and there is no menu: the mode is run from the editor or the command line. **No solver code changed.**

- **Hooks in `JellyPopGame`.** `_build_level()`, `_apply_attachments()`, `attachment_pin_count()`, `_suspend_attachments()`, `_resume_attachments()`, `_forget_attachments()`, `_clear_attachments()`, `_trajectory_blocked()` and `depth_rule_enabled()`. In the base game each does exactly what the code did before (wall adhesion only, no level body; `GameEffects` draws the depth line only when `depth_rule_enabled()`); the 199 game checks print the same PASS/FAIL lines as before the hooks on both backends.
- **`PuzzleLevel` (Resource, one per level).** Ceiling on/off, `ceiling_y` (underside = collision edge, 100), `ceiling_thickness` (24), ceiling adhesion on/off and its tolerance (1.5 px), and switches for the max-depth and launcher-jam rules (both **off** in the scene). It is a sub-resource of the scene.
- **Ceiling.** A static rectangle from wall to wall, built once with `SoftBody2D.build_static_outline()` (particle radius 6) and kept across restarts; it collides through the existing contact pipeline. Merge results are kept below it (`clear_of_bounds()` override) and the aiming guide stops at it.
- **`CeilingAdhesion`.** Same structure as `WallAdhesion` (per-body record, original masses copied once, suspend/resume for Jelly Grip, forget, clear, rebuild check). A particle whose circle top is within the tolerance of the underside is pinned **in place** (inverse mass 0, previous position = position, no snap). It runs after the walls; each skips particles that already have inverse mass 0, so a particle holds at most one pin. **Default rule: unlimited pinning** (every touching particle, every tick, permanent). An **opt-in attachment lifecycle** exists (`PuzzleLevel.ceiling_pin_cap`, `ceiling_window_ticks`; both 0 by default): the window opens at first contact, pins the touching particles nearest the contact point up to the cap, and closes at the cap or after the window; nothing is ever unpinned except by Grip. Optional per-tier caps: `PuzzleLevel.ceiling_pin_caps_by_tier` (empty by default), applied at spawn through `CeilingAdhesion.set_body_pin_cap()`. Optional **balanced anchors** (`PuzzleLevel.ceiling_balanced_anchors`, `ceiling_anchor_min`/`max`, off by default): each window tick picks a ring-adjacent run of anchor_min..anchor_max touching particles, containing the existing pins, whose mean x is closest to the jelly's centroid x on the opening tick; it overrides the caps. SESSION-022 §6.3 to §6.5 compare the configurations; the default awaits the owner's choice.
- **Two-type sandbox (§6.6 of SESSION-022).** `JellyPuzzleGame.JellyType`: **Normal** (blue) never sticks; **Clinger** (orange) sticks to the side walls and the ceiling. The type is recorded per body at spawn, and `_apply_attachments()` passes only clinger bodies to `WallAdhesion` and `CeilingAdhesion`. The type for the next shot is chosen with the `PuzzleControls` button (top centre) or the T key; the launcher, the NEXT preview and the shot flash use its colour through the `JellyPopGame.jelly_color()` hook (tier colour in the game). Restart selects Normal.
- **Rules.** No merging (`_resolve_merges()` does nothing unless `PuzzleLevel.merging_enabled`), so no score, combo or Grip charge. No game over (`_update_loss_timers()` keeps both timers at 0; no depth line). `PuzzleLevel.max_jellies` (300) replaces the game's 48 on a duplicated config. `_submit_best()` does nothing, so no best score is written (the sound setting is still saved).
- **Known behaviour.** The bottom launcher gets buried by the pile after about 20–33 jellies; later shots bump. The HUD still shows score, "BEST" (from the main game's save) and the unusable Grip bar. (With merging re-enabled: a merge at the ceiling drops its result.)
- **Tests.** `tests/run_puzzle_tests.gd` (151 checks, both backends, identical output); `tests/ceiling_probe.gd` measures ceiling deformation per configuration (SESSION-022 §6.1 and §6.3).

## Audio

The project's only audio asset is `sound/spencer_yk-little-slimex27s-adventure-151007.mp3`, a 1 min 43 s stereo music track (44.1 kHz, 256 kb/s, about -16 LUFS; one continuous piece, checked by waveform, spectrogram and silence detection). It is imported with looping on and used as background music. There are no recorded effect sounds, so the event sounds stay the sine sweeps synthesised at start-up (SESSION-017).

| Event | Sound |
|---|---|
| Run starts (start, restart, Play again) | Music from the beginning, looping, at -10 dB |
| Pause, app in background, sound off | Music paused in place; resumes where it stopped |
| Shot | Short falling tone (`shoot`) |
| Launcher bumps a blocking jelly | Low noisy thud (`bump`) |
| Merge | Rising tone; higher for small tiers and for longer combos, so chain merges climb in pitch (`merge`) |
| Two top-tier jellies pop | Long rising sweep (`pop`) |
| Jelly Grip ready / activated | Rising tone, high / normal pitch (`grip`) |
| Game over | Music stops; falling tone (`over`) |
| Jelly-to-jelly or jelly-to-static collisions | Silent: no suitable asset, and the solver reports no collision events |
| Interface buttons | Silent: no suitable asset |

Effects play from a pool of 6 players; the same effect is not started again within 0.05 s (`MIN_REPEAT`), so several merges in one physics step play once. Bumps are already limited by the reload time. The **Sound** button on the pause screen turns music and effects off or on (`JellyPopGame.set_sound_enabled`); the setting is kept in the save file next to the best score. All players stop when the scene leaves the tree. Nothing plays in headless runs (the dummy driver never releases finished playbacks), but `GameSfx.play_counts` still counts started effects for the tests.

## Screen adaptation and input

The game sets the root window's stretch aspect to `expand` at run time (the project setting, used by the lab, is unchanged) and positions the camera so the 480 × 854 design view is always fully visible: extra height appears above the play area, where the HUD sits; extra width shows the walls. The HUD is anchored to the screen edges; touch targets are at least 48 px in design units. Bars, buttons and overlays stop the mouse, and gameplay reads only unhandled input, so tapping the interface never aims or shoots. Touch uses Godot's mouse-from-touch emulation. On Android the back key pauses and resumes instead of quitting (`set_quit_on_go_back(false)`), and the game pauses when the application is paused.

## Tests

`tests/run_game_tests.gd` (headless, both backends, exit code 0/1; 104 checks in SESSION-017, 118 in SESSION-018, 169 in SESSION-019, 171 in SESSION-020, 199 since SESSION-021) covers tiers, the open-container level (no static body; a jelly dropped over the launcher lands on the floor and blocks the launch spot), shooting, input aiming, bumps, an unobstructed straight-up shot that falls back onto the floor, side shots from the launch point, same and different tier merges, merge exclusivity and cooldown, chain merge with combo, score and grip charge, the combo tracker, the grip state machine, grip dragging (no jumps, nothing through a wall or the floor, a jelly pressed into the floor under the launcher), pause, the maximum-depth rule (pile depth = deepest bottom edge of hanging jellies for every tier; equal to the limit allowed, 0.01 px deeper too deep; flying, floor and floor-corner jellies excluded; tiers 0, 3 and 6 just inside the limit keep the game going, two 78° shots too; tiers 0, 3 and 6 with the bottom edge past the limit and the centre not end the game after exactly the depth time; Grip lifting the jelly drains the timer; the HUD warning), game over, launcher jam, restart cleanup, best-score persistence and audio (music start, pause, resume, stop at game over and restart; effect events; repeat throttle; the persisted sound setting and its button label), and wall adhesion (both walls, pin position and masses, no sliding for three tiers, deformation limits, a collision with an attached jelly, merging at the wall and the merge result adhering, the floor not sticky, Jelly Grip suspend and re-adhere with the original masses, restart cleanup, and bit-identical results with adhesion on and off away from the walls). Its output is identical on the GDScript and Rust backends.
