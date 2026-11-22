class_name SoftBodyParams
extends Resource
## Material parameters for a soft body.
##
## One instance can be shared by many bodies so that a single edit (e.g. from the
## debug panel) affects all of them live. Parameters marked "structural" require
## SoftBody2D.build() to be called again before they take effect.

## Structural: number of particles on the boundary ring.
@export_range(6, 64, 1) var particle_count: int = 20
## Structural: outer visual radius in pixels (particle ring + particle radius).
@export_range(10.0, 200.0, 0.5) var radius: float = 54.0
## Total mass. Gravity is mass-independent (as in reality); mass matters for
## jelly-vs-jelly pushes and how strongly the pointer can drag the jelly.
@export_range(0.1, 20.0, 0.1) var mass: float = 1.0

## Overall firmness: resistance to deformation, implemented as a per-substep
## pull toward the rest shape (rotation-aware shape matching). This is the main
## "jelly vs. rubber" control. Measured with tests/tune_sweep.gd: perimeter edge
## stiffness barely changes squash/stretch, this parameter does.
@export_range(0.0, 0.5, 0.005) var stiffness: float = 0.015
## Perimeter edge (stretch) stiffness in [0, 1], per substep and independent of
## the iteration count. Keeps particles evenly spaced along the outline.
@export_range(0.0, 1.0, 0.01) var edge_stiffness: float = 0.35
## Stiffness of the "skip one" edges that resist sharp corners / folding.
@export_range(0.0, 1.0, 0.01) var bending_stiffness: float = 0.12
## How strongly the enclosed area is held at its rest value (the "pressure").
@export_range(0.0, 1.0, 0.01) var area_stiffness: float = 0.5
## Target area multiplier. 1.0 = rest area; >1 inflates, <1 deflates.
@export_range(0.5, 1.5, 0.01) var pressure: float = 1.0

## Internal damping per second: damps wobble relative to the body's mean motion,
## so it does not slow free fall or throws.
@export_range(0.0, 10.0, 0.05) var damping: float = 1.2
## Restitution of particles against static boundaries, in [0, 1].
@export_range(0.0, 1.0, 0.01) var elasticity: float = 0.35
## Tangential velocity removed per boundary contact substep, in [0, 1].
@export_range(0.0, 1.0, 0.01) var friction: float = 0.06


## Copies every exported value from another params instance.
func copy_from(other: SoftBodyParams) -> void:
	particle_count = other.particle_count
	radius = other.radius
	mass = other.mass
	stiffness = other.stiffness
	edge_stiffness = other.edge_stiffness
	bending_stiffness = other.bending_stiffness
	area_stiffness = other.area_stiffness
	pressure = other.pressure
	damping = other.damping
	elasticity = other.elasticity
	friction = other.friction
