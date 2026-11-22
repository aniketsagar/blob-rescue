class_name ConstraintSolver
extends RefCounted
## Runs a body's internal constraints.
##
## Stiff constraints (perimeter edges, area) run every solver iteration.
## Stiffness values in SoftBodyParams are per-substep, and are converted to
## per-iteration values with k_iter = 1 - (1 - k)^(1 / iterations) so the
## jelly feels roughly the same whatever the iteration count. Changing the
## iteration count then mostly trades accuracy for cost instead of changing the
## material.
##
## Weak, smoothing constraints (bending, shape matching = firmness) run once per
## substep with k used directly. They do not need iterative convergence, and
## this halves the per-iteration cost (measured with tests/profile_physics.gd).
##
## XPBD migration point: replace the k_iter conversion with per-constraint
## compliance (alpha / dt^2) and accumulated lambdas. Callers stay the same.


static func iteration_stiffness(k: float, iterations: int) -> float:
	var clamped := clampf(k, 0.0, 1.0)
	if clamped >= 1.0:
		return 1.0
	return 1.0 - pow(1.0 - clamped, 1.0 / float(maxi(iterations, 1)))


## Called `iterations` times per substep.
static func solve_iteration(body: SoftBody2D, iterations: int) -> void:
	var p := body.params
	body.edge_constraints.solve(body, iteration_stiffness(p.edge_stiffness, iterations))
	body.area_constraint.solve(body, iteration_stiffness(p.area_stiffness, iterations), p.pressure)


## Called once per substep, before the iterations.
static func solve_substep(body: SoftBody2D) -> void:
	var p := body.params
	body.bend_constraints.solve(body, clampf(p.bending_stiffness, 0.0, 1.0))
	body.shape_constraint.solve(body, clampf(p.stiffness, 0.0, 1.0))
