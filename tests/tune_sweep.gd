extends SceneTree
## Material tuning sweep: measures how parameter choices affect feel metrics.
## Run: Godot_console.exe --headless --path . --script res://tests/tune_sweep.gd
##
## Metrics per configuration:
##   squash  - min height/width during first impact (lower = squishier)
##   settle  - seconds until mean particle speed < 0.02 px/step
##   rest    - resting height/width
##   stretch - max height / rest height while the top is dragged 160 px up

const DT := 1.0 / 60.0


func _initialize() -> void:
	print("edge   stiff  area  |  squash  settle  rest  stretch")
	for stiffness in [0.35]:
		for shape in [0.0, 0.005, 0.015, 0.04, 0.1, 0.2]:
			_measure(stiffness, shape, 0.5)
	quit()


func _make(stiffness: float, shape: float, area: float) -> Array:
	var world := SoftBodyWorld.new()
	var params := SoftBodyParams.new()
	params.edge_stiffness = stiffness
	params.stiffness = shape
	params.area_stiffness = area
	var body := SoftBody2D.new(params, Vector2(240, 240))
	world.add_body(body)
	return [world, body]


func _measure(stiffness: float, shape: float, area: float) -> void:
	var made := _make(stiffness, shape, area)
	var world: SoftBodyWorld = made[0]
	var body: SoftBody2D = made[1]
	var squash := 10.0
	var settle := -1.0
	for tick in 600:
		world.step(DT)
		if tick > 30 and tick < 120:
			squash = minf(squash, body.aabb.size.y / body.aabb.size.x)
		if settle < 0.0 and tick > 60 and body.mean_step_speed() < 0.02:
			settle = tick * DT
	var rest_height := body.aabb.size.y
	var rest := rest_height / body.aabb.size.x

	var grab_point := body.centroid + Vector2(0, -body.params.radius * 0.6)
	world.grab.begin(body, grab_point)
	var stretch := 0.0
	for i in 60:
		world.grab.target = grab_point + Vector2(0, -160.0 * minf(float(i + 1) / 30.0, 1.0))
		world.step(DT)
		stretch = maxf(stretch, body.aabb.size.y / rest_height)
	print("%.2f   %.3f  %.2f  |  %.2f    %.2fs   %.2f  %.2f" % [stiffness, shape, area, squash, settle, rest, stretch])
	world.free()
