class_name BlobRescueRenderer
extends Node2D
## Blob Rescue scenery and effects. Two instances in the scene:
## - front = false (behind the jellies): the ceiling and the safe zone at the bottom;
## - front = true (above the blob): explosion flashes and rings, "Saved!" and "Ouch!"
##   texts, and a cross over a dead baby.
## Reads the game and listens to its signals; never touches physics.

@export var front: bool = false

const CEILING_COLOR := Color(0.13, 0.14, 0.19)
const CEILING_EDGE := Color(0.55, 0.6, 0.78, 0.45)
const SAFE_COLOR := Color(0.3, 1.0, 0.55, 0.08)
const SAFE_EDGE := Color(0.4, 1.0, 0.6, 0.5)

var game: BlobRescueGame
## Each: {kind, pos, life, max_life, radius, text, color}
var _effects: Array[Dictionary] = []


func _ready() -> void:
	if game == null:
		game = owner as BlobRescueGame
	if game == null or not front:
		return
	game.exploded.connect(func(at: Vector2, radius: float, _removed: float, killed: int) -> void:
		_effects.append({kind = "blast", pos = at, life = 0.45, max_life = 0.45, radius = radius})
		if killed > 0:
			_effects.append({kind = "text", pos = at + Vector2(0, -40), life = 1.6, max_life = 1.6, text = "Ouch!", color = Color(1.0, 0.35, 0.35)}))
	game.baby_rescued.connect(func(at: Vector2) -> void:
		_effects.append({kind = "text", pos = at + Vector2(0, -30), life = 1.2, max_life = 1.2, text = "Saved!", color = Color(0.5, 1.0, 0.65)}))
	game.restarted.connect(func() -> void: _effects.clear())


func _process(delta: float) -> void:
	if not front:
		return
	for e in _effects:
		e.life -= delta
	_effects = _effects.filter(func(e: Dictionary) -> bool: return e.life > 0.0)
	queue_redraw()


func _draw() -> void:
	if game == null:
		return
	if not front:
		_draw_scenery()
		return
	var font := ThemeDB.fallback_font
	for e in _effects:
		var t: float = 1.0 - e.life / e.max_life
		match e.kind:
			"blast":
				var r: float = e.radius * (0.5 + 0.7 * t)
				draw_circle(e.pos, r * 0.8, Color(1.0, 0.75, 0.3, 0.45 * (1.0 - t)), true, -1.0, true)
				draw_arc(e.pos, r, 0.0, TAU, 40, Color(1.0, 0.95, 0.7, 0.9 * (1.0 - t)), 4.0, true)
			"text":
				var pos: Vector2 = e.pos + Vector2(0, -30.0 * t)
				var width := font.get_string_size(e.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
				draw_string_outline(font, pos - Vector2(width * 0.5, 0), e.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, 5, Color(0, 0, 0, 0.7 * (1.0 - t)))
				draw_string(font, pos - Vector2(width * 0.5, 0), e.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color(e.color, 1.0 - t * t))
	for jelly in game.jellies:
		if game.is_dead(jelly):
			var c := jelly.body.centroid
			var s := 12.0
			draw_line(c + Vector2(-s, -s), c + Vector2(s, s), Color(1.0, 0.3, 0.3), 5.0, true)
			draw_line(c + Vector2(-s, s), c + Vector2(s, -s), Color(1.0, 0.3, 0.3), 5.0, true)


func _draw_scenery() -> void:
	var b := JellyPopLevel.BOUNDS
	var top := BlobRescueGame.CEILING_Y
	draw_rect(Rect2(LevelRenderer.EXTENT.position.x, LevelRenderer.EXTENT.position.y, LevelRenderer.EXTENT.size.x, top - LevelRenderer.EXTENT.position.y), CEILING_COLOR)
	draw_line(Vector2(b.position.x, top), Vector2(b.end.x, top), CEILING_EDGE, 2.0)
	var zone := Rect2(b.position.x, game.safe_zone_top, b.size.x, b.end.y - game.safe_zone_top)
	draw_rect(zone, SAFE_COLOR)
	var x := b.position.x
	while x < b.end.x:
		draw_line(Vector2(x, game.safe_zone_top), Vector2(minf(x + 12.0, b.end.x), game.safe_zone_top), SAFE_EDGE, 2.0)
		x += 22.0
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(b.position.x + 8, game.safe_zone_top + 20), "SAFE ZONE", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, SAFE_EDGE)
