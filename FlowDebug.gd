@tool
extends Node2D

const Flow = preload("res://FlowField.gd")

var field: Dictionary = {}

func set_field(value: Dictionary) -> void:
	field = value
	queue_redraw()

func _draw() -> void:
	if field.is_empty():
		return
	var size: Vector2i = field["size"]
	var walk: PackedByteArray = field["walk"]
	var dirs: PackedVector2Array = field["dirs"]
	for y in range(size.y):
		for x in range(size.x):
			var i := y * size.x + x
			if walk[i] == 0 or dirs[i].length_squared() < 0.01:
				continue
			var center := (Vector2(x, y) + Vector2.ONE * 0.5) * Flow.CELL
			var d := dirs[i].normalized()
			var tip := center + d * 4.0
			var color := Color("#65e9ff")
			draw_line(center - d * 4.0, tip, color, 2, true)
			draw_line(tip, tip - d.rotated(0.65) * 3.0, color, 2, true)
			draw_line(tip, tip - d.rotated(-0.65) * 3.0, color, 2, true)

