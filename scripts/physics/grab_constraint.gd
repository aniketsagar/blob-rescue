class_name GrabConstraint
extends RefCounted
## Soft pointer constraint used for mouse/touch dragging.
##
## Grabs the particle nearest the pointer plus a few neighbours (with falloff
## weights) and pulls each toward pointer + its grab offset. Because Verlet
## velocity is implicit (x - x_prev), the jelly naturally keeps the pointer's
## velocity on release, so flinging needs no extra code.
## Heavier jellies follow the pointer more loosely.
##
## Displacement limiter
## --------------------
## The pull is a fraction of the remaining distance to the pointer, so a pointer
## that is far from the jelly (a fast mouse, or a jump) used to move the grabbed
## particles by tens of pixels in a single substep. That is far more than the
## Verlet integrator allows ordinary motion (one particle radius per substep, see
## VerletIntegrator), so the particles could jump straight through the thin ring
## of another jelly, and nothing pushes them back out.
##
## The limiter bounds the net displacement this constraint itself contributes to
## each grabbed particle during one substep to
##     cap = body.particle_radius * max_step_factor
## begin_substep() zeroes a per-particle accumulator of the grab's own
## contribution; solve() adds each iteration's pull to it and trims the pull so the
## accumulated vector never exceeds `cap`. Only the grab's own contribution is
## counted, so displacement from the edge/area/shape constraints or from the
## integrator does not use up the budget.
##
## Verlet state: the limiter reads and writes `positions` only. `prev_positions`
## is never touched, so the limiter creates no velocity of its own. The (capped)
## displacement simply becomes part of `pos - prev` for the next substep, exactly
## as the uncapped displacement did before, and the integrator then applies its
## usual one-radius clamp. A release therefore needs no special handling: there is
## no hidden state, and the fling is whatever `pos - prev` is at that moment.

## Per-substep pull strength in [0, 1] for a jelly of mass 1.
var strength: float = 0.35

## Largest net grab displacement per particle per substep, in particle radii.
## 1.0 matches the integrator's own per-substep limit (about 7 px, i.e. roughly
## 1750 px/s of drag speed at 4 substeps x 60 Hz). Raise it for a snappier pointer,
## lower it for firmer collisions. Zero or negative disables the limiter (the
## behaviour before SESSION-002 Step 2), which is useful for A/B comparisons.
var max_step_factor: float = 1.0

var body: SoftBody2D = null
var target := Vector2.ZERO
var _indices := PackedInt32Array()
var _offsets := PackedVector2Array()
var _weights := PackedFloat32Array()
## Net displacement the grab has applied to each grabbed particle in this substep.
var _applied := PackedVector2Array()


func is_active() -> bool:
	return body != null


## The grabbed patch, chosen by begin(), for backends that apply the grab
## themselves: particle indices, offsets from the pointer and weights.
func patch_indices() -> PackedInt32Array:
	return _indices


func patch_offsets() -> PackedVector2Array:
	return _offsets


func patch_weights() -> PackedFloat32Array:
	return _weights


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
		_applied.append(Vector2.ZERO)
	return true


func release() -> void:
	body = null
	_indices.clear()
	_offsets.clear()
	_weights.clear()
	_applied.clear()


## Starts a new substep: clears the displacement budget. Call once per substep,
## before the solver iterations (SoftBodyWorld.step does this).
func begin_substep() -> void:
	for g in _applied.size():
		_applied[g] = Vector2.ZERO


func solve(iterations: int) -> void:
	if body == null:
		return
	var k_total := clampf(strength / sqrt(maxf(body.params.mass, 0.05)), 0.02, 0.95)
	var k := ConstraintSolver.iteration_stiffness(k_total, iterations)
	var pos := body.positions # shared storage, see SoftBody2D note
	var limited := max_step_factor > 0.0
	var cap := body.particle_radius * max_step_factor
	var cap_sq := cap * cap
	for g in _indices.size():
		var i := _indices[g]
		if i >= body.particle_count:
			continue
		var goal := target + _offsets[g]
		var delta := (goal - pos[i]) * (k * _weights[g])
		if limited:
			# Trim the pull so the grab's net displacement this substep stays <= cap.
			var total := _applied[g] + delta
			if total.length_squared() > cap_sq:
				total = total.normalized() * cap
				delta = total - _applied[g]
			_applied[g] = total
		pos[i] += delta
