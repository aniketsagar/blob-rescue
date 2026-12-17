# Milestone A1: baby blast push (2026-12-17)

Surviving babies are now pushed away from explosions. Terrain damage and death rules are unchanged. Full record: `session-log/reports/SESSION-027.md`.

## Files changed
| File | Change |
|---|---|
| `scripts/gameplay/blob_rescue_game.gd` | the push (diff below) |
| `tests/run_blob_tests.gd` | 33 new checks |
| `docs/architecture/BLOB-RESCUE-PROTOTYPE.md` | describes the push |
| `docs/session-log/BASELINE-STATUS.md`, `HANDOVER.md` | current state |
| `docs/session-log/reports/SESSION-027.md` and `SESSION-027-data/` | report and raw logs (new) |

## Settings (on the scene root)
| Parameter | Value | Meaning |
|---|---|---|
| `baby_push_radius` | 90 px | to the baby's centre; 0 turns the push off |
| `baby_push_speed` | 350 px/s | at the blast centre (a survivor gets about 200 at most) |
| `baby_push_falloff` | 1.0 | linear fade |
| `baby_push_max_speed` | 500 px/s | limit; never slows a faster baby |

## Test results
- Blob suite: 107/107 on Rust and GDScript. Native suite: 57/57.
- Not run: `cargo test`, windowed audio check, hands-on play, Android.

## Things to know
- The effect is small: a side blast at 40 px moved an enclosed baby 32 px (7 px without the push).
- In 100 random scripted games, failures went from 7 to 11; cause not established.
- The baby's wobble is dropped at the instant of the push.
- It is not shown that the push frees a baby through a side opening.

## Gameplay code diff
```diff
diff --git a/scripts/gameplay/blob_rescue_game.gd b/scripts/gameplay/blob_rescue_game.gd
index 1245c59..1d708ea 100644
--- a/scripts/gameplay/blob_rescue_game.gd
+++ b/scripts/gameplay/blob_rescue_game.gd
@@ -25,6 +25,9 @@ extends JellyPopGame
 ##   touched it, or if the blast centre is within baby_kill_distance of the baby's
 ##   collision edge (the nearest particle circle). Blob material does not shield;
 ##   explosion_radius only affects the blob;
+## - blast push: every surviving baby whose centre is within baby_push_radius of the
+##   blast centre gets a velocity away from it, strongest at the centre and added to
+##   what it already has. Blob material does not block it;
 ## - win when every baby is rescued; loss as soon as one dies. Both end the run
 ##   (end_game(): world paused); restart() rebuilds the blob and the babies.
 ## Off in this mode: merging, wall adhesion, depth and jam game over, score/best score.
@@ -67,6 +70,17 @@ signal blob_changed
 @export var baby_kill_distance: float = 14.0
 ## A bomb explodes by itself this long after launch.
 @export var fuse_time: float = 3.0
+@export_group("Blast push")
+## A blast pushes babies whose centre is closer than this (independent of
+## explosion_radius). 0 turns the push off.
+@export var baby_push_radius: float = 90.0
+## Push speed (px/s) at the blast centre.
+@export var baby_push_speed: float = 350.0
+## Shape of the fade with distance: speed x (1 - d / radius) ^ falloff; 1 = linear.
+@export_range(0.25, 4.0, 0.05) var baby_push_falloff: float = 1.0
+## A push never takes a baby above this speed (px/s). A baby already moving faster
+## keeps its speed. The solver's own limit is about 1,195 px/s.
+@export var baby_push_max_speed: float = 500.0
 
 var field := BlobField.new()
 var outcome: Outcome = Outcome.NONE
@@ -250,8 +264,8 @@ func _bomb_touching_baby(bomb: JellyController) -> JellyController:
 
 
 ## Explodes at `at`: damages the blob, rebuilds the changed rows, kills babies hit
-## directly (`direct`, or any baby whose edge is within baby_kill_distance), then
-## checks for failure. Public for tests and tools.
+## directly (`direct`, or any baby whose edge is within baby_kill_distance), pushes
+## the survivors, then checks for failure. Public for tests and tools.
 func explode_at(at: Vector2, direct: JellyController = null) -> int:
 	var removed := field.damage(at, explosion_radius, explosion_damage)
 	if field.dirty_row_min >= 0:
@@ -261,6 +275,8 @@ func explode_at(at: Vector2, direct: JellyController = null) -> int:
 		if baby == direct or baby_edge_distance(baby, at) <= baby_kill_distance:
 			_kill(baby)
 			killed += 1
+	for baby in babies(): # the dead are no longer listed
+		_push_baby(baby, at)
 	exploded.emit(at, explosion_radius, removed, killed)
 	blob_changed.emit()
 	if killed > 0:
@@ -277,6 +293,29 @@ func baby_edge_distance(baby: JellyController, at: Vector2) -> float:
 	return best - baby.body.particle_radius
 
 
+## The velocity (px/s) a blast at `at` gives a baby centred at `from`. Straight up if
+## the two coincide.
+func baby_push_velocity(from: Vector2, at: Vector2) -> Vector2:
+	var away := from - at
+	var distance := away.length()
+	if distance >= baby_push_radius:
+		return Vector2.ZERO
+	var direction := away / distance if distance > 0.001 else Vector2.UP
+	return direction * baby_push_speed * pow(1.0 - distance / baby_push_radius, baby_push_falloff)
+
+
+## Adds the blast push to the baby's mean velocity. set_step_velocity() makes the
+## velocity uniform, so the baby's wobble at that instant is dropped.
+func _push_baby(baby: JellyController, at: Vector2) -> void:
+	var push := baby_push_velocity(baby.body.centroid, at)
+	if push == Vector2.ZERO:
+		return
+	var h := _substep_seconds()
+	var current := baby.body.mean_step_velocity() / h
+	var pushed := (current + push).limit_length(maxf(baby_push_max_speed, current.length()))
+	baby.body.set_step_velocity(pushed * h)
+
+
 func _kill(baby: JellyController) -> void:
 	babies_dead += 1
 	baby.renderer.base_color = DEAD_COLOR
```
