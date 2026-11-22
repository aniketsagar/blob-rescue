class_name JellyController
extends Node2D
## Scene-side owner of one jelly: creates its SoftBody2D, registers it with the
## SoftBodyWorld and hands it to the renderer. Future gameplay state (jelly
## level/tier, merge cooldowns, etc.) belongs here, not in the physics classes.

@onready var renderer: JellyRenderer = $Renderer

var body: SoftBody2D
var world: SoftBodyWorld


## Must be called right after instancing, before or after adding to the tree.
func setup(p_world: SoftBodyWorld, params: SoftBodyParams, spawn_position: Vector2, color: Color) -> void:
	world = p_world
	body = SoftBody2D.new(params, spawn_position)
	world.add_body(body)
	if is_node_ready():
		_bind_renderer(color)
	else:
		ready.connect(_bind_renderer.bind(color), CONNECT_ONE_SHOT)


func _bind_renderer(color: Color) -> void:
	renderer.body = body
	renderer.base_color = color


## Rebuilds geometry (e.g. after a particle-count change), keeping position.
func rebuild() -> void:
	if body == null:
		return
	if world.grab.body == body:
		world.grab.release()
	body.build(body.centroid)


## Removes the body from the simulation immediately and frees the node.
func despawn() -> void:
	if world != null and body != null:
		world.remove_body(body)
	body = null
	if renderer != null:
		renderer.body = null
	queue_free()


func _exit_tree() -> void:
	if world != null and body != null:
		world.remove_body(body)
