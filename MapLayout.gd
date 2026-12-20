@tool
extends Node2D

const Flow = preload("res://FlowField.gd")
const Region = preload("res://TerrainRegion.gd")
const CollisionOverlay = preload("res://NavigationDebugOverlay.gd")

enum MapTheme { OUTPOST, BRIAR_PASS, CITADEL }

@export var map_size := Vector2i(2304, 1296):
	set(value):
		map_size = Vector2i(maxi(64, value.x), maxi(64, value.y))
		queue_redraw()
@export_enum("Outpost", "Briar Pass", "Citadel") var map_theme: int = MapTheme.OUTPOST:
	set(value):
		map_theme = value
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
	normalize_visual_layer_order()
	_schedule_debug()
	_update_collision_overlay()
	var art := get_node_or_null("EnvironmentArt")
	if art != null and art.has_method("set_geometry") and _navigation_geometry != null:
		art.call("set_geometry", _navigation_geometry)
	queue_redraw()

## Establish a stable world draw stack. Roads are above the MapLayout
## background but below walls, environment art, defense markers and the
## runtime gameplay nodes added after the map instance. Keep all layers at Z 0
## so descendants cannot jump over Main's Gate, swarm, towers or soldiers.
func normalize_visual_layer_order() -> void:
	# Move the canonical world layers to the front in their intended draw order.
	# The map root draws its base ground first, then children at Z 0 render in
	# scene-tree order. Main's Gate, towers, swarm and HumanArmy are added after
	# the map instance, so they remain above every terrain fill.
	var ordered_layers: Array[String] = ["Terrain", "Roads", "Walls", "EnvironmentArt", "DefensePosts", "Spawn", "GateMarker", "BlockArea", "FlowDebug"]
	var target_index := 0
	for layer_name: String in ordered_layers:
		var layer := get_node_or_null(layer_name) as Node2D
		if layer == null:
			continue
		if layer.get_index() != target_index:
			move_child(layer, target_index)
		layer.z_index = 0
		target_index += 1

func _draw() -> void:
	var background := Color("#526947")
	match map_theme:
		MapTheme.BRIAR_PASS:
			background = Color("#304a37")
		MapTheme.CITADEL:
			background = Color("#5e6558")
	draw_rect(Rect2(Vector2.ZERO, Vector2(map_size)), background)
	_draw_landforms()

func _draw_landforms() -> void:
	# These shapes sit outside/around the traversable battlefield. The playable
	# surface itself is tinted per map on Terrain/Battlefield so it cannot be
	# covered by this parent draw pass.
	match map_theme:
		MapTheme.OUTPOST:
			_draw_patch(PackedVector2Array([Vector2(0, 0), Vector2(860, 0), Vector2(760, 150), Vector2(430, 205), Vector2(0, 175)]), Color("#617b4b"))
			_draw_patch(PackedVector2Array([Vector2(0, 1100), Vector2(420, 1080), Vector2(850, 1190), Vector2(1000, 1296), Vector2(0, 1296)]), Color("#4b663f"))
			_draw_patch(PackedVector2Array([Vector2(1510, 0), Vector2(2304, 0), Vector2(2304, 250), Vector2(1980, 220), Vector2(1720, 120)]), Color("#5d7547"))
		MapTheme.BRIAR_PASS:
			_draw_patch(PackedVector2Array([Vector2(0, 0), Vector2(2304, 0), Vector2(2304, 300), Vector2(1980, 245), Vector2(1650, 285), Vector2(1260, 210), Vector2(850, 260), Vector2(430, 205), Vector2(0, 285)]), Color("#203d2d"))
			_draw_patch(PackedVector2Array([Vector2(0, 1010), Vector2(420, 1060), Vector2(840, 1100), Vector2(1260, 1060), Vector2(1690, 1110), Vector2(2304, 1020), Vector2(2304, 1296), Vector2(0, 1296)]), Color("#294632"))
			_draw_patch(PackedVector2Array([Vector2(0, 350), Vector2(185, 390), Vector2(285, 520), Vector2(210, 710), Vector2(0, 770)]), Color("#35543a"))
		MapTheme.CITADEL:
			_draw_patch(PackedVector2Array([Vector2(0, 0), Vector2(2304, 0), Vector2(2304, 330), Vector2(2040, 300), Vector2(1850, 245), Vector2(1450, 285), Vector2(980, 235), Vector2(510, 275), Vector2(0, 310)]), Color("#686d5e"))
			_draw_patch(PackedVector2Array([Vector2(0, 1000), Vector2(480, 1020), Vector2(950, 1060), Vector2(1450, 1020), Vector2(1900, 1050), Vector2(2304, 990), Vector2(2304, 1296), Vector2(0, 1296)]), Color("#555e51"))

func _draw_patch(points: PackedVector2Array, tint: Color) -> void:
	draw_colored_polygon(points, tint)

func regions(group: String) -> Array:
	var result: Array = []
	var road_parent := get_node_or_null("Roads") as Node2D
	var terrain_parent := get_node_or_null("Terrain") as Node2D
	var wall_parent := get_node_or_null("Walls") as Node2D

	if group == "Walls":
		_append_region_children(wall_parent, result)
		return result
	if group == "Roads":
		# Older maps used Terrain for all walkable ground. Keep that lookup valid.
		_append_region_children(road_parent if road_parent != null else terrain_parent, result)
		return result
	if group != "Terrain":
		_append_region_children(get_node_or_null(group) as Node2D, result)
		return result

	# If a map has authored Roads, treat those as the walkable route network.
	# Battlefield polygons are then only a visual/base layer, not a blanket
	# declaration that every point on the map is traversable. Rough-ground
	# overlays remain active and can still modify movement cost.
	var has_authored_roads := false
	if road_parent != null:
		for child in road_parent.get_children():
			if child is Region and child.kind == Region.Kind.ROAD and child.control_points.size() >= 3:
				has_authored_roads = true
				break

	if has_authored_roads:
		# Rasterize roads first so rough-ground regions can modify road costs
		# without accidentally becoming isolated walkable islands.
		_append_region_children(road_parent, result)
		if terrain_parent != null:
			for child in terrain_parent.get_children():
				if not (child is Region) or child.control_points.size() < 3:
					continue
				if child.kind != Region.Kind.BATTLEFIELD:
					_append_one_region(child, result)
	else:
		if terrain_parent != null:
			_append_region_children(terrain_parent, result)
		_append_region_children(road_parent, result)
	return result

func _append_region_children(parent: Node2D, target: Array) -> void:
	if parent == null:
		return
	for child in parent.get_children():
		if child is Region and child.control_points.size() >= 3:
			_append_one_region(child, target)

func _append_one_region(child: Region, target: Array) -> void:
	var points := PackedVector2Array()
	var to_layout: Transform2D = global_transform.affine_inverse() * child.global_transform
	for point in child.polygon:
		points.append(to_layout * point)
	var terrain_cost := 1
	if child.kind == Region.Kind.ROUGH_GROUND:
		terrain_cost = 2
	elif child.kind == Region.Kind.WALL:
		terrain_cost = 0
	target.append({"points": points, "cost": terrain_cost})

func set_navigation_geometry(geometry) -> void:
	_navigation_geometry = geometry
	var art := get_node_or_null("EnvironmentArt")
	if art != null and art.has_method("set_geometry"):
		art.call("set_geometry", geometry)
	_update_collision_overlay()
	queue_redraw()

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
	var state: Array = [gate_position(), block_center(), map_theme]
	for group in ["Terrain", "Roads", "Walls"]:
		var parent := get_node_or_null(group)
		if parent != null:
			for child in parent.get_children():
				if child is Region:
					state.append([child.global_transform, child.control_points, child.kind])
	var signature := hash(state)
	if signature != _editor_signature:
		_editor_signature = signature
		queue_redraw()
		if show_flow_arrows:
			_schedule_debug()
