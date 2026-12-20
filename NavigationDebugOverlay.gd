@tool
extends Node2D

var geometry

func set_geometry(value) -> void:
	geometry = value
	queue_redraw()

func _draw() -> void:
	if geometry == null:
		return
	for segment in geometry.boundary_segments:
		if segment.size() >= 2:
			draw_line(segment[0], segment[1], Color(1.0, 0.18, 0.12, 0.95), 1.5, true)
