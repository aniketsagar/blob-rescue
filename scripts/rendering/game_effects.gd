class_name GameEffects
extends Node2D
## Short-lived visual feedback: merge bursts, score pop-ups, shot flashes, the
## maximum-depth line and the Jelly Grip highlight. Reads game state and listens to its signals;
## never touches physics.

const MAX_EFFECTS := 48

var game: JellyPopGame

## Each effect: {kind, pos, color, life, max_life, radius, text}
var _effects: Array[Dictionary] = []
var _time: float = 0.0


func _ready() -> void:
	if game == null:
		game = owner as JellyPopGame
	if game == null:
		return
	game.merged.connect(_on_merged)
	game.shot.connect(func(at: Vector2, tier: int) -> void:
		_add({kind = "ring", pos = at, color = game.jelly_color(tier), life = 0.25,
				radius = JellyTiers.get_tier(tier).radius * 1.3}))
	game.bumped.connect(func(at: Vector2) -> void:
		_add({kind = "text", pos = at + Vector2(0, -30), color = Color(1, 1, 1), life = 0.7, text = "Bump!"}))


func clear() -> void:
	_effects.clear()


func _on_merged(at: Vector2, from_tier: int, new_tier: int, points: int, combo: int) -> void:
	var tier := JellyTiers.get_tier(new_tier if new_tier >= 0 else from_tier)
	_add({kind = "ring", pos = at, color = tier.color, life = 0.45, radius = tier.radius * 1.8})
	_add({kind = "ring", pos = at, color = Color(1, 1, 1), life = 0.3, radius = tier.radius * 1.2})
	var label := "+%d" % points
	if new_tier < 0:
		label = "JELLY POP! " + label
	elif combo > 1:
		label += "  x%d" % combo
	_add({kind = "text", pos = at + Vector2(0, -tier.radius - 6), color = tier.color.lightened(0.3), life = 0.9, text = label})


func _add(effect: Dictionary) -> void:
	if _effects.size() >= MAX_EFFECTS:
		_effects.pop_front()
	effect.max_life = effect.life
	_effects.append(effect)


func _process(delta: float) -> void:
	_time += delta
	for i in range(_effects.size() - 1, -1, -1):
		_effects[i].life -= delta
		if _effects[i].life <= 0.0:
			_effects.remove_at(i)
	queue_redraw()


func _draw() -> void:
	if game == null:
		return
	if game.depth_rule_enabled():
		_draw_depth_line()
	_draw_grip_highlight()
	var font := ThemeDB.fallback_font
	for e in _effects:
		var t: float = 1.0 - e.life / e.max_life # 0 -> 1
		match e.kind:
			"ring":
				var color: Color = e.color
				draw_arc(e.pos, e.radius * (0.4 + 0.6 * t), 0.0, TAU, 40, Color(color, 1.0 - t), 6.0 * (1.0 - t) + 1.0, true)
			"text":
				var size := 22
				var pos: Vector2 = e.pos + Vector2(0, -40.0 * t)
				var width := font.get_string_size(e.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
				var color: Color = e.color
				draw_string_outline(font, pos - Vector2(width * 0.5, 0), e.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 5, Color(0, 0, 0, 0.7 * (1.0 - t)))
				draw_string(font, pos - Vector2(width * 0.5, 0), e.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(color, 1.0 - t * t))


## The maximum-depth line: world y of the open top plus config.max_depth. A hanging
## jelly whose bottom edge goes below it counts toward game over; the band below the
## line lights up while that timer runs.
func _draw_depth_line() -> void:
	var y := JellyPopLevel.CONTAINER_TOP_Y + game.config.max_depth
	var b := JellyPopLevel.BOUNDS
	var level := game.depth_level()
	var color := Color(1.0, 0.3, 0.35, 0.35)
	if level > 0.0:
		color = Color(1.0, 0.25, 0.3, 0.55 + 0.45 * absf(sin(_time * 10.0)))
		draw_rect(Rect2(b.position.x, y, b.size.x, 60.0), Color(1.0, 0.2, 0.25, 0.12 + 0.18 * level))
	var x := b.position.x
	while x < b.end.x:
		draw_line(Vector2(x, y), Vector2(minf(x + 14.0, b.end.x), y), color, 2.0)
		x += 24.0


func _draw_grip_highlight() -> void:
	if not game.grip.is_active():
		return
	var pulse := 0.5 + 0.5 * sin(_time * 6.0)
	var held := game.grip_jelly()
	for jelly in game.jellies:
		var radius := JellyTiers.get_tier(jelly.tier).radius
		if jelly == held:
			draw_arc(jelly.body.centroid, radius + 8.0, 0.0, TAU, 40, Color(1.0, 0.95, 0.5, 0.9), 4.0, true)
		else:
			draw_arc(jelly.body.centroid, radius + 5.0, 0.0, TAU, 32, Color(1.0, 0.95, 0.5, 0.15 + 0.2 * pulse), 2.0, true)
