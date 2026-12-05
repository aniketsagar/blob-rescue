class_name JellyPuzzleGame
extends JellyPopGame
## JellyPop puzzle mode, currently a two-type building sandbox (SESSION-022 §6.6):
## shoot jellies into an enclosed box and see what structures they make. Scene:
## scenes/main/jellypop_puzzle.tscn. The main game scene and its rules are unchanged;
## everything puzzle-specific lives here, in PuzzleLevel and in PuzzleControls.
##
## The box: the side walls and the floor are the world bounds (as in the game); the
## ceiling is a static body (PuzzleLevel.ceiling_rect()) built once and kept across
## restarts. Every jelly collides with all four and with every other jelly.
##
## Two jelly types, chosen before each shot (selected_type; the T key or the button
## of PuzzleControls toggles it):
## - NORMAL: falls, collides and deforms; never sticks to anything.
## - CLINGER: the same, and sticks to the side walls (WallAdhesion) and the ceiling
##   (CeilingAdhesion), unchanged adhesion code. Only clinger bodies are ever passed to
##   the two adhesion passes, so a normal jelly can't be pinned.
## The type is recorded per body at spawn; types are told apart by colour
## (NORMAL_COLOR, CLINGER_COLOR), which the launcher and the HUD's "next" preview show
## for the selected type (JellyPopGame.jelly_color()).
##
## Sandbox rules, through JellyPopGame's hooks:
## - no merging (PuzzleLevel.merging_enabled, off): _resolve_merges() does nothing, so
##   no merge, combo, score or Jelly Grip charge happens; the merge code is untouched;
## - no game over: the maximum-depth and launcher-jam timers never run, and the depth
##   line is not drawn (a blocked launch spot still bumps the blocking jelly);
## - live jellies limited only by PuzzleLevel.max_jellies (300, a safety cap);
## - merge placement and the aiming guide stay below the ceiling;
## - no best score is recorded (the sound setting is still saved);
## - restart empties the box and selects NORMAL again.

enum JellyType { NORMAL, CLINGER }

const NORMAL_COLOR := Color("6fa8ff")
const CLINGER_COLOR := Color("ffa23a")

signal jelly_type_changed(type: int)

@export var level: PuzzleLevel

## The type the next shot (and any spawn) gets.
var selected_type: JellyType = JellyType.NORMAL

var ceiling := CeilingAdhesion.new()
## The static ceiling body (null if the level has no ceiling).
var ceiling_body: SoftBody2D = null
var static_bodies: Array[SoftBody2D] = []

var _static_params := SoftBodyParams.new()
## SoftBody2D -> JellyType, recorded at spawn.
var _types := {}


func _build_level() -> void:
	if level == null:
		level = PuzzleLevel.new()
	config = config.duplicate() # this mode's cap must not leak into a shared config
	config.max_jellies = level.max_jellies
	ceiling.enabled = level.ceiling_enabled and level.ceiling_adhesion_enabled
	ceiling.ceiling_y = level.ceiling_y
	ceiling.tolerance = level.ceiling_adhesion_tolerance
	ceiling.pin_cap = level.ceiling_pin_cap
	ceiling.window_ticks = level.ceiling_window_ticks
	ceiling.balanced = level.ceiling_balanced_anchors
	ceiling.anchor_min = level.ceiling_anchor_min
	ceiling.anchor_max = level.ceiling_anchor_max
	if level.ceiling_enabled:
		var body := SoftBody2D.new(_static_params, Vector2.ZERO)
		body.build_static_outline(level.ceiling_outline(), PuzzleLevel.CEILING_PARTICLE_RADIUS)
		world.add_body(body)
		static_bodies.append(body)
		ceiling_body = body


# --- Jelly types ---

func set_selected_type(type: JellyType) -> void:
	if type == selected_type:
		return
	selected_type = type
	jelly_type_changed.emit(selected_type)


func toggle_selected_type() -> void:
	set_selected_type(JellyType.CLINGER if selected_type == JellyType.NORMAL else JellyType.NORMAL)


## The type recorded for `body` (NORMAL for an unknown body).
func type_of(body: SoftBody2D) -> int:
	return _types.get(body, JellyType.NORMAL)


func is_clinger(body: SoftBody2D) -> bool:
	return type_of(body) == JellyType.CLINGER


static func type_color(type: int) -> Color:
	return CLINGER_COLOR if type == JellyType.CLINGER else NORMAL_COLOR


static func type_name(type: int) -> String:
	return "Clinger" if type == JellyType.CLINGER else "Normal"


## Jellies are coloured by type here, not by tier: the selected type's colour.
func jelly_color(_tier_index: int) -> Color:
	return type_color(selected_type)


func restart() -> void:
	selected_type = JellyType.NORMAL
	super()
	jelly_type_changed.emit(selected_type)


# --- Attachments: clinger jellies only; walls first, then the ceiling ---

func _apply_attachments() -> void:
	var clingers: Array[SoftBody2D] = []
	for jelly in jellies:
		if jelly.body != null and is_clinger(jelly.body):
			clingers.append(jelly.body)
	adhesion.apply(world, clingers)
	ceiling.apply(world, clingers)


func attachment_pin_count(body: SoftBody2D) -> int:
	return super(body) + ceiling.pinned_count(body)


func _suspend_attachments(body: SoftBody2D) -> void:
	super(body)
	ceiling.suspend(body)


func _resume_attachments(body: SoftBody2D) -> void:
	super(body)
	ceiling.resume(body)


func _forget_attachments(body: SoftBody2D) -> void:
	super(body)
	ceiling.forget(body)
	_types.erase(body)


func _clear_attachments() -> void:
	super()
	ceiling.clear()
	_types.clear()


## Spawns like the game, with the selected type (and its colour). With tier-dependent
## ceiling caps configured (PuzzleLevel.ceiling_pin_caps_by_tier), the new jelly gets
## its tier's cap.
func spawn_jelly(tier_index: int, at: Vector2, speed: Vector2) -> JellyController:
	var jelly := super(tier_index, at, speed)
	_types[jelly.body] = selected_type
	if not level.ceiling_pin_caps_by_tier.is_empty():
		ceiling.set_body_pin_cap(jelly.body, level.ceiling_pin_cap_for_tier(tier_index))
	return jelly


# --- Level geometry ---

## Below the ceiling as well as inside the walls and above the floor.
func clear_of_bounds(center: Vector2, radius: float) -> Vector2:
	var p := super(center, radius)
	if level.ceiling_enabled:
		p.y = maxf(p.y, level.ceiling_y + radius)
	return p


func _trajectory_blocked(p: Vector2, radius: float) -> bool:
	if level.ceiling_enabled and p.y < level.ceiling_y + radius:
		return true
	return super(p, radius)


# --- Rules ---

## No merging in the sandbox (unless the level turns it back on).
func _resolve_merges() -> void:
	if level.merging_enabled:
		super()


## No depth line: the sandbox has no depth rule.
func depth_rule_enabled() -> bool:
	return false


## No game over: the depth and jam timers never run.
func _update_loss_timers(_dt: float) -> void:
	depth_timer = 0.0
	jam_timer = 0.0


## T toggles the jelly type; everything else as in the game.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and (event as InputEventKey).physical_keycode == KEY_T:
		toggle_selected_type()
		get_viewport().set_input_as_handled()
		return
	super(event)


## Puzzle mode records no best score.
func _submit_best() -> void:
	pass
