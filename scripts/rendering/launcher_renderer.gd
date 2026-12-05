class_name LauncherRenderer
extends Node2D
## Draws the launcher: barrel pointing along the aim, the loaded jelly, the aiming
## guide while the player aims, and a short recoil after each shot. Reads game state
## only.

const BARREL_COLOR := Color(0.78, 0.82, 0.95)
const GUIDE_COLOR := Color(1.0, 1.0, 1.0, 0.75)

var game: JellyPopGame

var _recoil: float = 0.0


func _ready() -> void:
	if game == null:
		game = owner as JellyPopGame
	if game != null:
		game.shot.connect(func(_at: Vector2, _tier: int) -> void: _recoil = 1.0)


func _process(delta: float) -> void:
	_recoil = maxf(_recoil - delta * 5.0, 0.0)
	queue_redraw()


func _draw() -> void:
	if game == null:
		return
	var tier := JellyTiers.get_tier(game.current_tier)
	var origin := JellyPopLevel.LAUNCHER_TOP
	var direction := Vector2.UP.rotated(game.aim_angle)
	var ready := game.can_shoot()

	if game.aiming and game.state == JellyPopGame.State.PLAYING:
		var points := game.trajectory()
		for i in range(1, points.size()):
			var fade := 1.0 - float(i) / float(points.size())
			draw_circle(points[i], 3.0 + 2.0 * fade, Color(GUIDE_COLOR, 0.25 + 0.6 * fade), true, -1.0, true)

	# Barrel.
	var base := origin + Vector2(0, 2)
	var length := 34.0 - 10.0 * _recoil
	var tip := base + direction * length
	var barrel_color := BARREL_COLOR if ready else Color(BARREL_COLOR, 0.4)
	draw_line(base, tip, Color(0.1, 0.1, 0.14), 16.0, true)
	draw_line(base, tip, barrel_color, 11.0, true)
	draw_circle(base, 12.0, Color(0.2, 0.22, 0.3), true, -1.0, true)
	var jam := game.jam_level()
	if jam > 0.0:
		var pulse := 0.5 + 0.5 * absf(sin(Time.get_ticks_msec() * 0.01))
		draw_arc(JellyPopLevel.launch_point(tier.radius), tier.radius + 8.0, 0.0, TAU, 40,
				Color(1.0, 0.3, 0.35, 0.4 + 0.6 * pulse * jam), 3.0, true)

	# The loaded jelly, at the spot it will launch from.
	if game.state != JellyPopGame.State.GAME_OVER and not game.grip.is_active():
		var at := JellyPopLevel.launch_point(tier.radius)
		var alpha := 0.9 if ready else 0.45
		JellyIcon.draw(self, at, tier.radius * (1.0 - 0.15 * _recoil), game.jelly_color(game.current_tier), alpha)
