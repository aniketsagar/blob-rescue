class_name JellyPopLevel
extends RefCounted
## The MVP level: play-area bounds, static platforms and the launcher base, in world
## coordinates of the 480 x 854 design view.
##
## Platforms are not a separate collision system. Each one is a SoftBody2D built with
## build_static_outline(): a ring of particles with inverse mass 0 that the solver
## (GDScript or Rust) treats like any other body, so jellies collide with it through
## the normal contact, edge-skin and penetration-recovery passes. The visible shape
## is the outline inflated by STATIC_PARTICLE_RADIUS, which is exactly its collision
## edge.

const VIEW_SIZE := Vector2(480, 854)
## Walls at x = 14 and 466, floor at y = 770, open top (SoftBodyWorld.bounds).
const BOUNDS := Rect2(14.0, -4000.0, 452.0, 4770.0)
const STATIC_PARTICLE_RADIUS := 6.0
## Top of the launcher base (its apex, collision edge included).
const LAUNCHER_TOP := Vector2(240.0, 716.0)

## Visible (= collision) rectangles. Thickness 24 px: the particle ring is 12 px
## thick, so a jelly particle pushed into it by at most one particle radius per
## substep never reaches the middle (penetration recovery would then push it out
## of the wrong side).
const PLATFORMS: Array[Rect2] = [
	Rect2(14, 560, 136, 24),   # left shelf
	Rect2(126, 500, 24, 84),   # its lip (vertical)
	Rect2(330, 560, 136, 24),  # right shelf
	Rect2(176, 410, 128, 24),  # centre shelf, blocks the straight-up shot
	Rect2(14, 300, 110, 24),   # upper left shelf
	Rect2(356, 300, 110, 24),  # upper right shelf
	Rect2(356, 250, 24, 74),   # its lip (vertical)
]


## Particle outline (polygon through particle centres) of a visible rectangle.
static func rect_outline(rect: Rect2) -> PackedVector2Array:
	var r := rect.grow(-STATIC_PARTICLE_RADIUS)
	return PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])


## Particle outline of the launcher base: a low wedge on the floor, so jellies that
## land on it slide off into the floor basins on either side.
static func launcher_outline() -> PackedVector2Array:
	var r := STATIC_PARTICLE_RADIUS
	var floor_y := BOUNDS.end.y - r
	return PackedVector2Array([
		Vector2(LAUNCHER_TOP.x - 68.0, floor_y),
		Vector2(LAUNCHER_TOP.x, LAUNCHER_TOP.y + r),
		Vector2(LAUNCHER_TOP.x + 68.0, floor_y),
	])


## Every static outline of the level (platforms, then the launcher base).
static func static_outlines() -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	for rect in PLATFORMS:
		result.append(rect_outline(rect))
	result.append(launcher_outline())
	return result


## Where a shot jelly of `radius` appears: just above the launcher base.
static func launch_point(radius: float) -> Vector2:
	return Vector2(LAUNCHER_TOP.x, LAUNCHER_TOP.y - radius - 4.0)
