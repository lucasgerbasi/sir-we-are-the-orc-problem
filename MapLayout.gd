@tool
extends Node2D

const Flow = preload("res://FlowField.gd")
const Region = preload("res://TerrainRegion.gd")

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

var debug_blocked := false
var refresh_pending := false
var _editor_clock := 0.0
var _editor_signature := 0
var _fillet_signature := 0
var _fillet_cache: Array = []

func _ready() -> void:
	_schedule_debug()
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(map_size)), Color("#687361"))
	_draw_landforms()
	# Paint road shadows together so junctions have no lines through them.
	var roads := regions("Roads")
	for road in roads:
		var shadow := PackedVector2Array()
		for p in road.points:
			shadow.append(p + Vector2(0, 3))
		draw_colored_polygon(shadow, Color(0.12, 0.15, 0.10, 0.32))
	for road in roads:
		if road.get("fillet", false):
			draw_colored_polygon(road.points, Color("#b5a17b"))

func _draw_landforms() -> void:
	# Continuous, quiet terrain bands keep the routes easy to read.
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
	if group == "Roads" and result.size() > 1:
		var signature := hash(result)
		if signature != _fillet_signature:
			_fillet_signature = signature
			_fillet_cache = _road_fillets(result)
		result.append_array(_fillet_cache)
	return result

func _road_fillets(roads: Array) -> Array:
	var patches: Array = []
	var buckets: Dictionary = {}
	var edges: Array = []
	var used: Array[Vector2] = []
	const BUCKET := 32.0
	for r in range(roads.size()):
		var points: PackedVector2Array = roads[r].points
		for i in range(points.size()):
			var a := points[i]
			var b := points[(i + 1) % points.size()]
			var lo := a.min(b) / BUCKET
			var hi := a.max(b) / BUCKET
			var candidates: Dictionary = {}
			for y in range(floori(lo.y), floori(hi.y) + 1):
				for x in range(floori(lo.x), floori(hi.x) + 1):
					for id in buckets.get(Vector2i(x, y), []):
						candidates[id] = true
			for id in candidates:
				var edge: Array = edges[id]
				var other: int = edge[2]
				if other == r:
					continue
				var hit = Geometry2D.segment_intersects_segment(a, b, edge[0], edge[1])
				if hit == null:
					continue
				var p: Vector2 = hit
				var d1 := (b - a).normalized()
				var d2: Vector2 = (Vector2(edge[1]) - Vector2(edge[0])).normalized()
				if absf(d1.cross(d2)) < 0.15:
					continue
				var other_points: PackedVector2Array = roads[other].points
				if Geometry2D.is_point_in_polygon(p + d1 * 2, other_points):
					d1 = -d1
				if Geometry2D.is_point_in_polygon(p + d2 * 2, points):
					d2 = -d2
				var q1 := p + d1 * 32
				var q2 := p + d2 * 32
				var mid := (q1 + q2) * 0.5
				var covered := false
				for road in roads:
					if Geometry2D.is_point_in_polygon(mid, road.points):
						covered = true
						break
				for prior in used:
					if p.distance_squared_to(prior) < 25:
						covered = true
						break
				if covered:
					continue
				var patch := PackedVector2Array([p, q1])
				for step in range(1, 9):
					var t := float(step) / 8.0
					patch.append(q1 * (1 - t) * (1 - t) + p * 2 * (1 - t) * t + q2 * t * t)
				if not Geometry2D.triangulate_polygon(patch).is_empty():
					patches.append({"points": patch, "cost": mini(int(roads[r].cost), int(roads[other].cost)), "fillet": true})
					used.append(p)
			var edge_id := edges.size()
			edges.append([a, b, r])
			for y in range(floori(lo.y), floori(hi.y) + 1):
				for x in range(floori(lo.x), floori(hi.x) + 1):
					var key := Vector2i(x, y)
					if not buckets.has(key):
						buckets[key] = []
					buckets[key].append(edge_id)
	return patches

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
