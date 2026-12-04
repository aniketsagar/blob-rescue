class_name JellyPopConfig
extends Resource
## Tunable values of the JellyPop game loop, in one place. Tier properties are in
## JellyTiers, the level shape in JellyPopLevel.

@export_group("World")
## Gravity of the game world in px/s^2 (the Jelly Lab uses 1400). Lower, so a shot
## climbs high within the launch-speed limit (see JellyTiers). Chosen for the old
## platform level and kept unchanged for the open container.
@export var gravity: float = 1050.0

@export_group("Launcher")
## Launch speed in px/s. Must stay below the smallest tier's speed limit (~1,190).
@export var launch_speed: float = 1150.0
## Seconds between shots.
@export var reload_time: float = 0.45
## Shots are limited to this many degrees either side of straight up.
@export var max_aim_degrees: float = 78.0
## Relative chance of each tier as the next shot (index = tier). Only these tiers
## are ever shot.
@export var shot_weights := PackedFloat32Array([0.45, 0.35, 0.2])
## Upward speed in px/s given to a jelly that blocks the launch spot when the player
## shoots (the shot bumps it instead of spawning on top of it).
@export var bump_speed: float = 700.0

@export_group("Merging")
## Two particles of different jellies count as touching when closer than this
## fraction of their summed particle radii (1.0 = exact contact distance).
@export var merge_contact_factor: float = 1.25
## A jelly can merge only after it has existed this long (s). Protects a freshly
## merged jelly from merging again in the same step and makes chains visible.
@export var merge_cooldown: float = 0.12
## Fraction of the two source jellies' mean velocity the merged jelly keeps.
@export var merge_velocity_keep: float = 0.5
## Score for two top-tier jellies popping (before the combo multiplier).
@export var top_tier_pop_score: int = 200

@export_group("Combo")
## A merge within this many seconds of the previous one extends the combo.
@export var combo_window: float = 2.0
## Score multiplier = 1 + combo_score_step * (combo - 1).
@export var combo_score_step: float = 0.5

@export_group("Jelly Grip")
## Charge needed to activate (the meter's maximum).
@export var grip_charge_max: float = 100.0
## Charge per merge, plus a bonus per combo level above 1 (counted up to
## grip_combo_bonus_cap levels).
@export var grip_charge_per_merge: float = 12.0
@export var grip_charge_per_combo: float = 6.0
@export var grip_combo_bonus_cap: int = 4
## How long Jelly Grip lasts once activated (s), and how many drags it allows.
@export var grip_duration: float = 8.0
@export var grip_max_drags: int = 3
## The drag target is kept within this many radii of the jelly's centre, so the
## jelly is pulled toward the pointer instead of being stretched across the level.
@export var grip_leash_radii: float = 1.6

@export_group("Game over")
## Maximum depth of the hanging pile, in px below the open top of the container
## (JellyPopLevel.CONTAINER_TOP_Y = world y 0; depth grows downward). The hanging
## pile is every jelly attached to a side wall (at least one pinned particle) whose
## bounds do not reach the floor (see JellyPopGame.pile_depth()). Its depth is the
## lowest bottom edge of those jellies: the largest body.aabb.end.y, which includes
## the particle radius, i.e. the real collision edge, not the centre. The pile is too
## deep when that depth is strictly greater than max_depth.
## Default 716 = the launcher's height (JellyPopLevel.LAUNCHER_TOP.y): the pile may
## not hang below the launcher. The deepest a single shot into an empty container
## hangs is 695 (78 deg, SESSION-021 probe), so no single shot ends the game.
@export var max_depth: float = 716.0
## The pile staying too deep for this many seconds ends the game.
@export var depth_time: float = 3.0
## A jelly counts as resting on the floor (not hanging) when its bottom edge is
## within this many px of the floor.
@export var floor_contact_tolerance: float = 1.0
## The launch spot staying blocked by jellies for this many seconds also ends the
## game (the floor around the launcher is full). Shooting bumps a blocking jelly away.
@export var jam_time: float = 4.0
## When the depth or jam condition clears, its timer runs back down at this many
## times real time (instead of resetting at once), so repeated short visits or
## bumps add up but a single brief bounce never ends the game.
@export var timer_recovery_rate: float = 2.0

@export_group("Wall adhesion (experiment)")
## Jellies stick to the left and right container walls (see WallAdhesion).
@export var wall_adhesion_enabled: bool = true
## A particle whose centre is within this distance (px) of its wall-contact position
## counts as touching the wall.
@export var wall_adhesion_tolerance: float = 0.5

@export_group("Limits")
## Hard cap on live jellies (a safety net; the depth and jam rules normally end the game first).
@export var max_jellies: int = 48
