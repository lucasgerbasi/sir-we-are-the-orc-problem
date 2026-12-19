@tool
extends Marker2D

enum Kind { ARCHER_TOWER, KNIGHT }

@export var kind: Kind = Kind.ARCHER_TOWER:
	set(value):
		kind = value
		queue_redraw()
@export_range(40.0, 400.0) var radius := 210.0:
	set(value):
		radius = value
		queue_redraw()
@export_range(0.2, 5.0) var interval := 1.0
@export_range(0.0, 5.0) var start_delay := 0.0
@export_range(1.0, 80.0) var health := 12.0

func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	var color := Color("9fc0dd") if kind == Kind.ARCHER_TOWER else Color("e8a44e")
	draw_arc(Vector2.ZERO, radius, 0, TAU, 64, Color(color, 0.55), 2, true)
	draw_circle(Vector2.ZERO, radius, Color(color, 0.08))
	draw_circle(Vector2.ZERO, 16, Color(color, 0.85))
	draw_string(ThemeDB.fallback_font, Vector2(-40, -22), "TOWER" if kind == Kind.ARCHER_TOWER else "KNIGHT", HORIZONTAL_ALIGNMENT_CENTER, 80, 12, color)
