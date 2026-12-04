class_name JellyPopLevel
extends RefCounted
## The JellyPop level: an open container (left wall, right wall, floor; open top)
## and the launch point, in world coordinates of the 480 x 854 design view.
##
## Open container (SESSION-020): the internal platforms and lips were removed.
## SESSION-021 also removed the launcher base (a static wedge on the floor), so the
## level has no static body at all: the walls and floor are the edges of
## SoftBodyWorld.bounds, and the launcher is drawn but does not collide.
##
## Coordinates: world y grows downward (gravity is +y). The open top of the
## container is CONTAINER_TOP_Y (the top edge of the design view); the walls extend
## above it invisibly (BOUNDS reaches y = -4000) so a high shot falls back in.
## Depth is measured from CONTAINER_TOP_Y downward: depth = y - CONTAINER_TOP_Y.

const VIEW_SIZE := Vector2(480, 854)
## Walls at x = 14 and 466, floor at y = 770, open top (SoftBodyWorld.bounds).
const BOUNDS := Rect2(14.0, -4000.0, 452.0, 4770.0)
## The open top of the container (world y), the zero of depth.
const CONTAINER_TOP_Y := 0.0
## The launcher's pivot (barrel base). Shots start just above it.
const LAUNCHER_TOP := Vector2(240.0, 716.0)


## Depth of world y below the open top of the container (px, positive downward).
static func depth_of(y: float) -> float:
	return y - CONTAINER_TOP_Y


## Where a shot jelly of `radius` appears: just above the launcher pivot.
static func launch_point(radius: float) -> Vector2:
	return Vector2(LAUNCHER_TOP.x, LAUNCHER_TOP.y - radius - 4.0)
