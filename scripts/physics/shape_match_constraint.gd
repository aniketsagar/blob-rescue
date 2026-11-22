class_name ShapeMatchConstraint
extends RefCounted
## Weak rotation-aware shape matching (Mueller et al. 2005, rotation only).
##
## Each particle is pulled a fraction k toward its rest offset, rotated by the
## best-fit rotation of the current shape and placed at the current centroid:
##   goal_i = c + R(theta) * q_i,   dp_i = k * (goal_i - p_i)
## Because goals follow the body's own translation and rotation, this adds no
## net force or torque; it only restores shape. Its strength is
## SoftBodyParams.stiffness, the main firmness control. Even when weak it stops
## the ring from tangling or folding inside out under extreme drags or
## collisions, which pure springs and pressure cannot prevent.


func setup(_particle_count: int) -> void:
	pass


func solve(body: SoftBody2D, k: float) -> void:
	if k <= 0.0:
		return
	var center := body.compute_centroid()
	var angle := body.compute_rotation(center)
	var cs := cos(angle)
	var sn := sin(angle)
	var pos := body.positions # shared storage, see SoftBody2D note
	var inv := body.inv_masses
	var rest := body.rest_offsets
	for i in body.particle_count:
		if inv[i] <= 0.0:
			continue
		var q := rest[i]
		var goal := center + Vector2(q.x * cs - q.y * sn, q.x * sn + q.y * cs)
		pos[i] += (goal - pos[i]) * k
