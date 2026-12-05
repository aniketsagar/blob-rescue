class_name PuzzleLevel
extends Resource
## One level of the JellyPop puzzle mode (JellyPuzzleGame): the ceiling and the
## sandbox settings (merging, safety cap). There are no loss rules in this mode. The container (walls, floor, launcher) is the game's
## JellyPopLevel; this resource only adds to it.
##
## Ceiling (Construction Puzzle Phase 1, SESSION-022): a solid static body spanning
## wall to wall, built with SoftBody2D.build_static_outline() like the platforms of
## the earlier level, so it collides through the existing contact pipeline of both
## physics backends (no solver change). Its underside, the collision edge jellies
## touch, is at ceiling_y. It is ceiling_thickness thick: the static particle ring is
## 2 * CEILING_PARTICLE_RADIUS = 12 px thick, and a jelly particle moves at most one
## particle radius per substep, so 24 px keeps it from ever reaching the middle
## (penetration recovery would then push it out of the wrong side).
##
## Coordinates: world y grows downward; the ceiling occupies
## [ceiling_y - ceiling_thickness, ceiling_y] between the side walls.

## Particle radius of the static ceiling body (as the old platforms).
const CEILING_PARTICLE_RADIUS := 6.0

@export_group("Ceiling")
## Build the ceiling at all.
@export var ceiling_enabled: bool = true
## World y of the ceiling's underside (its collision edge). Below the HUD's top bar.
@export var ceiling_y: float = 100.0
## Thickness of the ceiling body in px (24 or more, see the class comment).
@export var ceiling_thickness: float = 24.0
## Jellies stick to the ceiling (CeilingAdhesion).
@export var ceiling_adhesion_enabled: bool = true
## A particle counts as touching the ceiling when the top of its collision circle is
## within this many px below the underside. The underside is a row of radius-6
## particles, so it is scalloped: a jelly particle between two of them rests up to
## about 1.1 px higher than under one.
@export var ceiling_adhesion_tolerance: float = 1.5
## Ceiling attachment lifecycle (CeilingAdhesion, experimental): most ceiling pins
## per jelly (0 = no cap) and the pinning window in ticks from first contact (0 = no
## time limit). Both 0 = unlimited pinning, the current default.
@export var ceiling_pin_cap: int = 0
@export var ceiling_window_ticks: int = 0
## Tier-dependent ceiling pin caps (index = tier; the last entry covers higher
## tiers). Empty (default) = ceiling_pin_cap for every tier. Experimental.
@export var ceiling_pin_caps_by_tier := PackedInt32Array()
## Balanced ceiling anchors (CeilingAdhesion, experimental): pick a ring-adjacent run
## of anchor_min..anchor_max touching particles balanced about the jelly's centre,
## whatever its rotation. Off by default; when on it replaces the pin caps and uses
## ceiling_window_ticks.
@export var ceiling_balanced_anchors: bool = false
@export var ceiling_anchor_min: int = 3
@export var ceiling_anchor_max: int = 4


## The ceiling pin cap for a jelly of `tier` (0 = no cap).
func ceiling_pin_cap_for_tier(tier: int) -> int:
	if ceiling_pin_caps_by_tier.is_empty():
		return ceiling_pin_cap
	return ceiling_pin_caps_by_tier[clampi(tier, 0, ceiling_pin_caps_by_tier.size() - 1)]

@export_group("Sandbox")
## Same-tier jellies merge (the game's merge rules). Off for the two-type sandbox
## experiment (SESSION-022 §6.6); the merge code itself is untouched.
@export var merging_enabled: bool = false
## Safety cap on live jellies, replacing JellyPopConfig.max_jellies (48) in this mode.
## Deliberately generous: the box (452 x 670 px below the ceiling) holds roughly 90
## jellies of the shot sizes at best, so the space, not this number, is the practical
## limit; shooting into a full box bumps the jelly on the launch spot instead.
@export var max_jellies: int = 300


## The visible (= collision) rectangle of the ceiling.
func ceiling_rect() -> Rect2:
	var b := JellyPopLevel.BOUNDS
	return Rect2(b.position.x, ceiling_y - ceiling_thickness, b.size.x, ceiling_thickness)


## Particle outline (polygon through particle centres) of the ceiling: the rectangle
## shrunk by the particle radius, so outline + radius is exactly the rectangle.
func ceiling_outline() -> PackedVector2Array:
	var r := ceiling_rect().grow(-CEILING_PARTICLE_RADIUS)
	return PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
