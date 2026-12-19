extends Node2D

const Nav = preload("res://NavigationField.gd")
@onready var navigation: Nav = $"../NavigationField"

func _draw() -> void:
	if not is_node_ready():
		return
	var p := navigation.block_center
	var r := navigation.block_radius
	draw_circle(p, r, Color("#454a3b"))
	draw_circle(p, r - 4, Color("#747c66"))
	var rng := RandomNumberGenerator.new()
	rng.seed = 52
	for i in range(18):
		var q := p + Vector2.RIGHT.rotated(rng.randf_range(0, TAU)) * rng.randf_range(0, r - 14)
		draw_circle(q, rng.randf_range(4, 10), Color("#626b56"))
