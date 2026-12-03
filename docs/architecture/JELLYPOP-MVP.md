# JellyPop MVP: gameplay architecture

The first playable game loop, built on the existing soft-body world (SESSION-017). The physics solver (GDScript reference and Rust port) is **unchanged**; the game is a layer on top of `SoftBodyWorld`.

Loop: aim → shoot → collide → merge → combo → Jelly Grip → rearrange → chain merge.

## Scene

`scenes/main/jellypop_game.tscn` (the project's main scene):

```
JellyPopGame (Node2D, scripts/gameplay/jellypop_game.gd)
├─ Camera2D            fitted by the game to any screen shape
├─ World               SoftBodyWorld, backend AUTO (Rust when the library is built)
├─ Level               LevelRenderer: background, walls, floor, platforms, launcher base
├─ Jellies             one jelly.tscn (JellyController + JellyRenderer) per live jelly
├─ Launcher            LauncherRenderer: barrel, loaded jelly, aiming guide, jam warning
├─ Effects             GameEffects: merge rings, score pop-ups, danger line, grip highlight
├─ Sfx                 GameSfx: background music (sound/) and synthesised effects
└─ UI (CanvasLayer)
   └─ Hud              GameHud: score, best, combo, next, grip meter/button, pause, overlays
```

The Jelly Lab (`scenes/main/jelly_lab.tscn`) is unchanged and still runs by path.

## Scripts

| Script | Role |
|---|---|
| `gameplay/jellypop_game.gd` | `JellyPopGame`: state machine (playing, paused, game over), launcher, merges, scoring, combo, Jelly Grip dragging, danger and jam, restart, input |
| `gameplay/jelly_tiers.gd` | `JellyTiers`: the only tier definition (name, colour, radius, particle count, mass, firmness, score, eye size, one shared `SoftBodyParams` per tier) |
| `gameplay/jellypop_config.gd` | `JellyPopConfig` Resource: every tunable of the loop (gravity, launch, merging, combo, grip, danger, limits) |
| `gameplay/jellypop_level.gd` | `JellyPopLevel`: bounds, platform rectangles, launcher base outline, launch point |
| `gameplay/merge_rules.gd` | `MergeRules`: pure merge selection (same tier, touching, old enough, not merging, one merge per jelly, spawn order) |
| `gameplay/combo_tracker.gd` | `ComboTracker`: consecutive merges within a time window |
| `gameplay/jelly_grip.gd` | `JellyGrip`: charge, ready, active, duration and drag count |
| `gameplay/save_data.gd` | `SaveData`: best score and the sound setting in `user://jellypop_save.cfg` (ConfigFile) |
| `gameplay/jelly_controller.gd` | Gains `tier`, `jelly_id`, `age`, `merging` (unused by the lab) |
| `rendering/level_renderer.gd`, `launcher_renderer.gd`, `game_effects.gd`, `jelly_icon.gd` | Drawing only; read game state |
| `audio/game_sfx.gd` | Background music from `sound/` and sine-sweep effects synthesised at start-up; throttles repeats; honours the sound setting; silent in headless runs |
| `ui/game_hud.gd` | Interface, built in code, anchored to the screen edges |

## Physics integration

**Timing.** `SoftBodyWorld.step()` now emits `stepped(dt)` after the solver finishes. `JellyPopGame._on_world_stepped()` advances everything that depends on simulated time (reload, jelly ages, combo window, grip timer, danger and jam timers) and applies merges. Bodies are therefore only added or removed between steps, never while the solver runs, and tests can drive the game deterministically by calling `world.step()`.

**Platforms and the launcher base are soft bodies with inverse mass 0.** `SoftBody2D.build_static_outline(outline, particle_radius)` builds a closed ring of particles along a polygon, spaced at most 1.6 particle radii apart, with every inverse mass 0 (`is_static = true`). Both solvers already skip or fully yield for zero inverse mass in integration (`prev = pos`), edges, bending, area, shape matching, particle contacts, edge-skin and penetration recovery, so a static body never moves (checked bit-for-bit by the game tests) and jellies collide with it through the existing contact pipeline. No collision code changed. The Rust adapter receives the outline through its existing `set_structure` / `set_state` calls. Platform rings are 12 px thick between particle centres (24 px visible): a jelly particle can be pushed into one by at most one particle radius per substep, so it never reaches the middle, where penetration recovery would push it out of the far side.

**Tiers.** Each tier has its own `SoftBodyParams` (radius, particle count, mass, firmness). The particle count grows with size so the particle radius stays 5 to 9 px. The integrator clamps a particle to one particle radius per substep, which caps the smallest tier at about 1,195 px/s; the launch speed (1,150 px/s) stays below it (asserted by a test). Game gravity is 1,050 px/s² (the lab uses 1,400) so shots reach the upper shelves.

**Shots and bumps** set a velocity with `SoftBody2D.set_step_velocity()`; nothing is teleported. A jelly is never spawned on top of another: if the launch spot is covered, the shot bumps the covering jelly instead and the loaded jelly stays.

**Merges.** `MergeRules.find_pairs()` picks pairs after each step: same tier; both at least `merge_cooldown` (0.12 s) old and not already merging; some particle of one within 1.25 × (ra + rb) of a particle of the other. Pairs are formed greedily in spawn order, each jelly at most once. For each pair the game marks both `merging`, removes both bodies, and (unless they were the top tier, which pops for a bonus) spawns the next tier as a new soft body. Its position is the candidate (midpoint, toward each source, or up to 0.75 radius above the midpoint) with the least circle overlap with the remaining jellies, cleared of platforms, walls and floor (`merge_position`, `clear_of_statics`). It keeps half the sources' mean velocity. A merge result is younger than the cooldown, so it can chain only on a later step: no recursion, no duplicate bodies.

**Score** = tier score × (1 + 0.5 × (combo − 1)). **Combo**: a merge within 2 s of the previous one extends it. **Grip charge** per merge: 12, plus 6 per combo level above 1 (counted up to 4 levels).

**Jelly Grip** uses the world's existing `GrabConstraint` (displacement-limited, see `grab_constraint.gd`). Each step the target is kept within 1.6 radii of the jelly's centre (`_update_grip_target`), so the jelly is pulled toward the pointer and collides on the way instead of being stretched across a platform. Collisions stay on for every body. It lasts 8 s or 3 drags, whichever ends first. Shooting is off while it is active.

**Game over** when (a) a jelly older than 1.5 s keeps its top edge above the danger line (y = 170) for 3 s, or (b) the launch spot stays covered for 4 s (the floor around the launcher is full). When a condition clears, its timer drains at twice real time instead of resetting at once, so a single brief bounce never ends the game but repeated visits or bump spam add up. Game over pauses the world, ends Jelly Grip and blocks input; restart removes every jelly body (the statics stay) and resets score, combo, grip, timers and the launcher queue.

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
| Jelly-to-jelly or jelly-to-platform collisions | Silent: no suitable asset, and the solver reports no collision events |
| Interface buttons | Silent: no suitable asset |

Effects play from a pool of 6 players; the same effect is not started again within 0.05 s (`MIN_REPEAT`), so several merges in one physics step play once. Bumps are already limited by the reload time. The **Sound** button on the pause screen turns music and effects off or on (`JellyPopGame.set_sound_enabled`); the setting is kept in the save file next to the best score. All players stop when the scene leaves the tree. Nothing plays in headless runs (the dummy driver never releases finished playbacks), but `GameSfx.play_counts` still counts started effects for the tests.

## Screen adaptation and input

The game sets the root window's stretch aspect to `expand` at run time (the project setting, used by the lab, is unchanged) and positions the camera so the 480 × 854 design view is always fully visible: extra height appears above the play area, where the HUD sits; extra width shows the walls. The HUD is anchored to the screen edges; touch targets are at least 48 px in design units. Bars, buttons and overlays stop the mouse, and gameplay reads only unhandled input, so tapping the interface never aims or shoots. Touch uses Godot's mouse-from-touch emulation. On Android the back key pauses and resumes instead of quitting (`set_quit_on_go_back(false)`), and the game pauses when the application is paused.

## Tests

`tests/run_game_tests.gd` (headless, both backends, exit code 0/1; 104 checks in SESSION-017, 118 since SESSION-018) covers tiers, level statics, shooting, input aiming, bumps, shots against platforms, same and different tier merges, merge exclusivity and cooldown, chain merge with combo, score and grip charge, the combo tracker, the grip state machine, grip dragging (no jumps, no platform penetration, cannot be pulled through a shelf), pause, danger, game over, launcher jam, restart cleanup, best-score persistence and audio (music start, pause, resume, stop at game over and restart; effect events; repeat throttle; the persisted sound setting and its button label). Its output is identical on the GDScript and Rust backends.
