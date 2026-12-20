extends Label

# World-anchored label used by the HUD before a raid to mark the Spawn and
# Gate markers on the map.

@export var world_pos := Vector2.ZERO
@export var title := "SPAWN"

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	text = title
	reset_size()

func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	var view := get_viewport_rect().size
	var p := get_viewport().get_canvas_transform() * world_pos
	if p.x < 55.0 or p.x > view.x - 55.0 or p.y < 70.0 or p.y > view.y - 45.0:
		modulate.a = 0.0
		return
	modulate.a = 1.0
	position = (p - Vector2(size.x * 0.5, 24.0)).round()
