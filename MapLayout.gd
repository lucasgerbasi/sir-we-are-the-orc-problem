@tool
extends Node2D

const Flow = preload("res://FlowField.gd")
const Region = preload("res://TerrainRegion.gd")
const CollisionOverlay = preload("res://NavigationDebugOverlay.gd")

@export var map_size := Vector2i(1152, 648):
	set(value):
		map_size = Vector2i(maxi(64, value.x), maxi(64, value.y))
		queue_redraw()
@export_range(20.0, 300.0) var gate_half_width := 68.0
@export_range(20.0, 250.0) var block_radius := 65.0
@export var show_flow_arrows := false:
	set(value):
		show_flow_arrows = value
		_schedule_debug()
@export_group("Navigation Debug")
@export var show_collision_edges := false:
	set(value):
		show_collision_edges = value
		_update_collision_overlay()

var debug_blocked := false
var refresh_pending := false
var _editor_clock := 0.0
var _editor_signature := 0
var _navigation_geometry
var _collision_overlay: Node2D

func _ready() -> void:
	_schedule_debug()
	_update_collision_overlay()
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(map_size)), Color("#687361"))
	_draw_landforms()
	# Draw shadows for all road contours before their fills. Road intersections
	# are the union of the authored road regions; no synthetic wedge patches are
	# added, because their hidden straight closure edges could become collision
	# edges that do not read correctly at runtime.
	for road in regions("Roads"):
		var shadow := PackedVector2Array()
		for p in road.points:
			shadow.append(p + Vector2(0, 3))
		draw_colored_polygon(shadow, Color(0.12, 0.15, 0.10, 0.32))

func _draw_landforms() -> void:
	var levels := [0.20, 0.43, 0.70, 0.91]
	var shades := [Color("#6b7563"), Color("#66715f"), Color("#6a7462"), Color("#65705e")]
	for band in range(levels.size()):
		var points := PackedVector2Array()
		for step in range(65):
			var x := float(step) / 64.0
			var y: float = levels[band] + 0.047 * sin(x * TAU * 1.35 + band * 1.7) + 0.018 * sin(x * TAU * 3.2 + band)
			points.append(Vector2(x * map_size.x, y * map_size.y))
		points.append(Vector2(map_size.x, map_size.y))
		points.append(Vector2(0, map_size.y))
		draw_colored_polygon(points, shades[band])

func regions(group: String) -> Array:
	var result: Array = []
	var parent := get_node_or_null(group) as Node2D
	if parent == null:
		return result
	for child in parent.get_children():
		if child is Region and child.polygon.size() >= 3:
			var points := PackedVector2Array()
			var to_layout: Transform2D = global_transform.affine_inverse() * child.global_transform
			for p in child.polygon:
				points.append(to_layout * p)
			result.append({"points": points, "cost": 1 if child.kind == Region.Kind.MAIN_ROAD else 4})
	return result

func set_navigation_geometry(geometry) -> void:
	_navigation_geometry = geometry
	_update_collision_overlay()

func _update_collision_overlay() -> void:
	if not is_inside_tree():
		return
	if not show_collision_edges:
		if is_instance_valid(_collision_overlay):
			_collision_overlay.queue_free()
		_collision_overlay = null
		return
	if not is_instance_valid(_collision_overlay):
		_collision_overlay = CollisionOverlay.new()
		_collision_overlay.name = "NavigationCollisionOverlay"
		_collision_overlay.z_index = 30
		add_child(_collision_overlay)
	_collision_overlay.call("set_geometry", _navigation_geometry)

func spawn_position() -> Vector2:
	return (get_node("Spawn") as Node2D).position

func gate_position() -> Vector2:
	return (get_node("GateMarker") as Node2D).position

func block_center() -> Vector2:
	return (get_node("BlockArea") as Node2D).position

func set_debug_visible(value: bool, blocked: bool = false, cached_field: Dictionary = {}) -> void:
	debug_blocked = blocked
	show_flow_arrows = value
	var debug := get_node_or_null("FlowDebug")
	if debug != null and value and not cached_field.is_empty():
		debug.set_field(cached_field)
		debug.visible = true
	else:
		_schedule_debug()

func _schedule_debug() -> void:
	if not is_node_ready() or refresh_pending:
		return
	refresh_pending = true
	call_deferred("_refresh_debug")

func _refresh_debug() -> void:
	refresh_pending = false
	var debug := get_node_or_null("FlowDebug")
	if debug == null:
		return
	debug.visible = show_flow_arrows
	if show_flow_arrows:
		debug.set_field(Flow.build(self, debug_blocked))

func _process(delta: float) -> void:
	if not Engine.is_editor_hint():
		return
	_editor_clock += delta
	if _editor_clock < 0.5:
		return
	_editor_clock = 0.0
	var state: Array = [gate_position(), block_center()]
	for group in ["Roads", "Walls"]:
		var parent := get_node_or_null(group)
		if parent != null:
			for child in parent.get_children():
				if child is Region:
					state.append([child.global_transform, child.polygon, child.kind])
	var signature := hash(state)
	if signature != _editor_signature:
		_editor_signature = signature
		queue_redraw()
		if show_flow_arrows:
			_schedule_debug()
