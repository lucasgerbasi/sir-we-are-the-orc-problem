@tool
extends Marker2D

# Editor-only label for map anchors: spawn, gate and blockage.

@export var label := "SPOT":
	set(value):
		label = value
		queue_redraw()
@export var color := Color("e6ad57"):
	set(value):
		color = value
		queue_redraw()

func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	draw_circle(Vector2.ZERO, 7.0, Color(color, 0.9))
	draw_arc(Vector2.ZERO, 13.0, 0, TAU, 24, color, 2.0, true)
	draw_string(ThemeDB.fallback_font, Vector2(-60, -18), label, HORIZONTAL_ALIGNMENT_CENTER, 120, 13, color)
