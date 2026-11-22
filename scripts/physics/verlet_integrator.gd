class_name VerletIntegrator
extends RefCounted
## Position Verlet integration with internal damping.
##
##   v      = x - x_prev                          (velocity * dt, implicit)
##   x_new  = x + v + a * dt^2
##
## Damping is applied to each particle's deviation from the body's mean
## velocity, so it calms wobble without acting like air drag on falls/throws:
##   v_i = v_mean + (v_i - v_mean) * (1 - damping * dt)
## A small global air drag is applied on top.

const AIR_DRAG_PER_SECOND := 0.05


static func integrate(body: SoftBody2D, gravity: Vector2, dt: float, max_step: float) -> void:
	var n := body.particle_count
	var internal_keep := clampf(1.0 - body.params.damping * dt, 0.0, 1.0)
	var air_keep := clampf(1.0 - AIR_DRAG_PER_SECOND * dt, 0.0, 1.0)
	var gravity_step := gravity * (dt * dt)
	var mean_velocity := body.mean_step_velocity()
	var max_step_sq := max_step * max_step
	var pos := body.positions # shared storage, see SoftBody2D note
	var prev := body.prev_positions
	var inv := body.inv_masses

	for i in n:
		var p := pos[i]
		if inv[i] <= 0.0:
			prev[i] = p
			continue
		var v := p - prev[i]
		v = (mean_velocity + (v - mean_velocity) * internal_keep) * air_keep
		v += gravity_step
		# Clamp per-step displacement. This prevents particles tunnelling through
		# the ring of another jelly and keeps extreme settings from exploding.
		if v.length_squared() > max_step_sq:
			v = v.normalized() * max_step
		prev[i] = p
		pos[i] = p + v
