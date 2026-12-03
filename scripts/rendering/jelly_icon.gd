class_name JellyIcon
extends RefCounted
## A small static jelly picture (body, highlight, eyes) for previews: the loaded
## jelly on the launcher and the "next" box in the HUD. Not a physics jelly.


static func draw(canvas: CanvasItem, center: Vector2, radius: float, color: Color, alpha: float = 1.0) -> void:
	var fill := Color(color, 0.86 * alpha)
	canvas.draw_circle(center, radius, fill, true, -1.0, true)
	canvas.draw_circle(center, radius, Color(color.darkened(0.5), alpha), false, maxf(radius * 0.08, 1.5), true)
	canvas.draw_circle(center + Vector2(-0.35, -0.45) * radius, radius * 0.18, Color(1, 1, 1, 0.55 * alpha), true, -1.0, true)
	var ink := Color(color.darkened(0.82), 0.95 * alpha)
	for side in [-1.0, 1.0]:
		canvas.draw_circle(center + Vector2(side * 0.33, -0.06) * radius, radius * 0.1, ink, true, -1.0, true)
	canvas.draw_arc(center + Vector2(0, 0.12) * radius, radius * 0.1, 0.2 * PI, 0.8 * PI, 10, ink, maxf(radius * 0.04, 1.2), true)
