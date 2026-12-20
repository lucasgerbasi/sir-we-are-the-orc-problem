extends Control

# Gate health meter for the raid HUD. The node draws the bar; the GateLabel
# child shows the numbers on top.

const ThemeKit = preload("res://CampTheme.gd")

var ratio := 1.0:
	set(value):
		value = clampf(value, 0.0, 1.0)
		if not is_equal_approx(ratio, value):
			ratio = value
			queue_redraw()

func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	draw_rect(rect, ThemeKit.BG_DARK)
	if ratio > 0.0:
		var fill_color := ThemeKit.SUCCESS if ratio > 0.4 else ThemeKit.DANGER
		draw_rect(Rect2(Vector2.ZERO, Vector2(size.x * ratio, size.y)), fill_color)
	draw_rect(rect, ThemeKit.BORDER, false, 1.0)
