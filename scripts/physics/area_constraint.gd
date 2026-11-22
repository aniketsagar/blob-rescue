class_name AreaConstraint
extends RefCounted
## Global area-preservation ("pressure") constraint for a closed particle ring.
##
## C = A - A_target, with A from the shoelace formula
##   A = 1/2 * sum(x_i * y_{i+1} - x_{i+1} * y_i)
## Gradient for particle i:
##   dA/dx_i = 1/2 * (y_{i+1} - y_{i-1})
##   dA/dy_i = 1/2 * (x_{i-1} - x_{i+1})
## PBD step: s = -k * C / sum(w_i * |grad_i|^2),  dp_i = s * w_i * grad_i.
##
## Gradients are computed from the pre-update positions into a reusable scratch
## buffer so neighbouring updates do not bias each other.

var rest_area: float = 0.0
var _gradients := PackedVector2Array()


func setup(particle_count: int, p_rest_area: float) -> void:
	rest_area = p_rest_area
	_gradients.resize(particle_count)


func solve(body: SoftBody2D, k: float, pressure: float) -> void:
	if k <= 0.0:
		return
	var n := body.particle_count
	var pos := body.positions # shared storage, see SoftBody2D note
	var inv := body.inv_masses
	var grads := _gradients
	# Area and gradients in one pass over (prev, current, next) triples.
	var twice_area := 0.0
	var denominator := 0.0
	var prev := pos[n - 1]
	var cur := pos[0]
	for i in n:
		var next := pos[(i + 1) % n]
		twice_area += prev.x * cur.y - cur.x * prev.y
		var gradient := Vector2(next.y - prev.y, prev.x - next.x) * 0.5
		grads[i] = gradient
		denominator += inv[i] * gradient.length_squared()
		prev = cur
		cur = next
	if denominator < 1e-9:
		return
	var error := twice_area * 0.5 - rest_area * pressure
	var s := -k * error / denominator
	for i in n:
		pos[i] += grads[i] * (s * inv[i])
