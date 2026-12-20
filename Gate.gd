extends Node2D

var half_width := 68.0
var hp := 10.0
var max_hp := 10.0
var impact := 0.0

func set_span(value: float) -> void:
	half_width = value
	queue_redraw()

func set_health(value: float, maximum: float) -> void:
	if value < hp:
		impact = 0.18
	hp = value
	max_hp = maxf(1.0, maximum)
	queue_redraw()

func _process(delta: float) -> void:
	if impact > 0:
		impact = maxf(0, impact - delta)
		queue_redraw()

func _draw() -> void:
	var shake := Vector2(-impact * 18.0, 0)
	var rect := Rect2(shake + Vector2(-13, -half_width), Vector2(29, half_width * 2))
	draw_rect(rect, Color("#513825"))
	draw_rect(rect.grow(-3), Color("#805332"))
	for y in range(int(-half_width + 12), int(half_width - 4), 18):
		draw_line(shake + Vector2(-10, y), shake + Vector2(12, y), Color("#5f3c27"), 2)
	for y in [-half_width, half_width]:
		var tower := Rect2(shake + Vector2(-21, y - 12), Vector2(45, 24))
		draw_rect(Rect2(tower.position + Vector2(3, 4), tower.size), Color(0.12, 0.13, 0.08, 0.4))
		draw_rect(tower, Color("#4c3828"))
		draw_rect(tower.grow(-3), Color("#997044"))
		draw_line(tower.position + Vector2(5, 6), tower.end - Vector2(5, 6), Color("#65472e"), 2)
	if hp * 3.0 <= max_hp:
		draw_polyline(PackedVector2Array([shake + Vector2(9, -25), shake + Vector2(-2, -12), shake + Vector2(3, 3), shake + Vector2(-9, 16)]), Color("#412b1c"), 3)
