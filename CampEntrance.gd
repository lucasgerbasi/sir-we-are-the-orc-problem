extends Node2D

func _draw() -> void:
	draw_colored_polygon(PackedVector2Array([Vector2(-38, -32), Vector2(24, -32), Vector2(37, 29), Vector2(-27, 35)]), Color(0.10, 0.13, 0.08, 0.38))
	draw_colored_polygon(PackedVector2Array([Vector2(-34, -27), Vector2(22, -27), Vector2(22, 27), Vector2(-34, 27)]), Color("#50432a"))
	draw_colored_polygon(PackedVector2Array([Vector2(-31, -25), Vector2(-5, -31), Vector2(-5, 31), Vector2(-31, 25)]), Color("#637548"))
	draw_colored_polygon(PackedVector2Array([Vector2(-5, -31), Vector2(24, -24), Vector2(24, 24), Vector2(-5, 31)]), Color("#87955e"))
	draw_line(Vector2(-5, -31), Vector2(-5, 31), Color("#b1a776"), 2, true)
	for y in [-28, 28]:
		draw_circle(Vector2(-34, y), 3, Color("#51412b"))
		draw_circle(Vector2(26, y), 3, Color("#51412b"))
