class_name GrabConstraint
extends RefCounted
## Soft pointer constraint used for mouse/touch dragging.
##
## Grabs the particle nearest the pointer plus a few neighbours (with falloff
## weights) and pulls each toward pointer + its grab offset. Because Verlet
## velocity is implicit (x - x_prev), the jelly naturally keeps the pointer's
## velocity on release, so flinging needs no extra code.
## Heavier jellies follow the pointer more loosely.

## Per-substep pull strength in [0, 1] for a jelly of mass 1.
var strength: float = 0.35

var body: SoftBody2D = null
var target := Vector2.ZERO
var _indices := PackedInt32Array()
var _offsets := PackedVector2Array()
var _weights := PackedFloat32Array()


func is_active() -> bool:
	return body != null


## Starts dragging `p_body` at `point`. Returns false if nothing was grabbed.
func begin(p_body: SoftBody2D, point: Vector2) -> bool:
	release()
	var n := p_body.particle_count
	var nearest := -1
	var nearest_dist_sq := INF
	for i in n:
		var d := p_body.positions[i].distance_squared_to(point)
		if d < nearest_dist_sq:
			nearest_dist_sq = d
			nearest = i
	if nearest < 0:
		return false
	body = p_body
	target = point
	# Grab a small patch (about 1/5 of the ring) so the pull is not a single spike.
	var spread := maxi(1, n / 10)
	for o in range(-spread, spread + 1):
		var index := (nearest + o + n) % n
		_indices.append(index)
		_offsets.append(p_body.positions[index] - point)
		_weights.append(1.0 - absf(float(o)) / float(spread + 1))
	return true


func release() -> void:
	body = null
	_indices.clear()
	_offsets.clear()
	_weights.clear()


func solve(iterations: int) -> void:
	if body == null:
		return
	var k_total := clampf(strength / sqrt(maxf(body.params.mass, 0.05)), 0.02, 0.95)
	var k := ConstraintSolver.iteration_stiffness(k_total, iterations)
	for g in _indices.size():
		var i := _indices[g]
		if i >= body.particle_count:
			continue
		var goal := target + _offsets[g]
		body.positions[i] += (goal - body.positions[i]) * (k * _weights[g])
