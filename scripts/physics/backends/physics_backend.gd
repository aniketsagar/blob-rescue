class_name PhysicsBackend
extends RefCounted
## One way of advancing a SoftBodyWorld by a tick.
##
## The state everyone sees lives in the world's SoftBody2D objects, parameters,
## GrabConstraint and ContactBuffer. A backend reads it, advances the simulation and
## writes the results back. Gameplay, rendering, UI and tests therefore do not
## depend on the backend, and a world can change backend between any two ticks.
##
## A backend may replace a body's `positions` and `prev_positions` arrays during a
## step, so do not keep a reference to them across ticks.


## Advances `world` by `dt` seconds: every body, contacts, grab and the recovery of
## bodies with non-finite state.
func step(_world: SoftBodyWorld, _dt: float) -> void:
	push_error("PhysicsBackend.step is not implemented")


func backend_name() -> String:
	return ""
