extends Node

const Flow = preload("res://FlowField.gd")
const Layout = preload("res://MapLayout.gd")
const Geometry = preload("res://TerrainGeometry.gd")
const Units = preload("res://Units.gd")
const SAMPLE := 3.0
const BALL_RADIUS := 4.5

@onready var layout: Layout = $"../Map"
var geometry := Geometry.new()
var map_size := Vector2i.ZERO
var blocked := false
var open_field: Dictionary = {}
var blocked_field: Dictionary = {}
var field: Dictionary = {}
var open_samples := PackedVector2Array()
var blocked_samples := PackedVector2Array()
var samples := PackedVector2Array()
var sample_cols := 0
var open_spawn_dist := PackedInt32Array()
var blocked_spawn_dist := PackedInt32Array()
var gate_position := Vector2.ZERO
var spawn_position := Vector2.ZERO
var gate_half_width := 68.0
var blockers: Dictionary = {}
var blocker_items: Array[Dictionary] = []
# Flat mirror of blocker_items used by the per-unit movement hot paths so they
# avoid Dictionary lookups on every safe/engage/eject query.
var blocker_positions := PackedVector2Array()
var blocker_radii := PackedFloat32Array()
var blocker_reaches := PackedFloat32Array()
var next_blocker_id := 1
var block_center := Vector2.ZERO
var block_radius := 65.0
var rally_goal := Vector2.INF
var rally_samples := PackedVector2Array()
var rally_walk := PackedByteArray()
var rally_cols := 0
var rally_rows := 0
var commit_goal := Vector2.INF
var commit_samples := PackedVector2Array()
var commit_walk := PackedByteArray()
var commit_cols := 0
var commit_rows := 0

func _ready() -> void:
	gate_position = layout.gate_position()
	spawn_position = layout.spawn_position()
	gate_half_width = layout.gate_half_width
	block_center = layout.block_center()
	block_radius = layout.block_radius
	map_size = layout.map_size
	var walls := layout.regions("Walls")
	geometry.build(layout.regions("Terrain"), walls, map_size)
	if layout.has_method("set_navigation_geometry"):
		layout.set_navigation_geometry(geometry)
	var max_unit_radius := Units.max_collision_radius()
	open_field = Flow.build(layout, false, geometry, Vector2.INF, true, Vector2.INF, PackedInt32Array(), [], 0.0, max_unit_radius)
	blocked_field = Flow.build(layout, true, geometry, Vector2.INF, true, Vector2.INF, PackedInt32Array(), [], 0.0, max_unit_radius)
	open_spawn_dist = Flow.build(layout, false, geometry, spawn_position, true, Vector2.INF, PackedInt32Array(), [], 0.0, max_unit_radius)["distance"]
	blocked_spawn_dist = Flow.build(layout, true, geometry, spawn_position, true, Vector2.INF, PackedInt32Array(), [], 0.0, max_unit_radius)["distance"]
	open_samples = _bake_samples(open_field)
	blocked_samples = _bake_samples(blocked_field)
	_apply_field(false)

func _bake_samples(source: Dictionary) -> PackedVector2Array:
	var grid_size: Vector2i = source["size"]
	var grid_walk: PackedByteArray = source["walk"]
	var dirs: PackedVector2Array = source["dirs"]
	var cols := grid_size.x * 4
	var rows := grid_size.y * 4
	var raw := PackedVector2Array()
	raw.resize(cols * rows)
	for y in range(rows):
		for x in range(cols):
			var gx := (float(x) + 0.5) / 4.0 - 0.5
			var gy := (float(y) + 0.5) / 4.0 - 0.5
			var bx := floori(gx)
			var by := floori(gy)
			var fx := gx - float(bx)
			var fy := gy - float(by)
			var direction := Vector2.ZERO
			for oy in range(2):
				var cy := by + oy
				if cy < 0 or cy >= grid_size.y:
					continue
				for ox in range(2):
					var cx := bx + ox
					if cx < 0 or cx >= grid_size.x:
						continue
					var i := cy * grid_size.x + cx
					if grid_walk[i] == 0:
						continue
					var weight := (fx if ox == 1 else 1.0 - fx) * (fy if oy == 1 else 1.0 - fy)
					direction += dirs[i] * weight
			raw[y * cols + x] = direction.normalized()
	var output := raw.duplicate()
	for y in range(rows):
		for x in range(cols):
			var idx := y * cols + x
			if raw[idx].length_squared() > 0.1:
				continue
			var p: Vector2 = (Vector2(x, y) + Vector2.ONE * 0.5) * SAMPLE
			if not geometry.contains(p):
				continue
			var best_d := INF
			var best_dir := Vector2.ZERO
			for dy in range(-5, 6):
				var ny := y + dy
				if ny < 0 or ny >= rows:
					continue
				for dx in range(-5, 6):
					var nx := x + dx
					if nx < 0 or nx >= cols:
						continue
					var n := ny * cols + nx
					if raw[n].length_squared() < 0.1:
						continue
					var d2 := float(dx * dx + dy * dy)
					if d2 < best_d:
						best_d = d2
						best_dir = raw[n]
			output[idx] = best_dir
	return output

func _sample_grid(dirs: PackedVector2Array, walk: PackedByteArray, cols: int, rows: int, p: Vector2) -> Vector2:
	var gx := p.x / Flow.CELL - 0.5
	var gy := p.y / Flow.CELL - 0.5
	var bx := floori(gx)
	var by := floori(gy)
	var fx := gx - float(bx)
	var fy := gy - float(by)
	var direction := Vector2.ZERO
	for oy in range(2):
		var cy := by + oy
		if cy < 0 or cy >= rows:
			continue
		for ox in range(2):
			var cx := bx + ox
			if cx < 0 or cx >= cols:
				continue
			var i := cy * cols + cx
			if walk[i] == 0:
				continue
			var weight := (fx if ox == 1 else 1.0 - fx) * (fy if oy == 1 else 1.0 - fy)
			direction += dirs[i] * weight
	return direction.normalized()

func _apply_field(value: bool) -> void:
	blocked = value
	field = blocked_field if blocked else open_field
	samples = blocked_samples if blocked else open_samples
	sample_cols = int(field["size"].x) * 4

func set_blocked(value: bool) -> void:
	if blocked == value:
		return
	_apply_field(value)
	if rally_goal != Vector2.INF:
		build_rally_field(rally_goal)
	elif commit_goal != Vector2.INF:
		_build_commit_field(commit_goal)
	if layout.show_flow_arrows:
		layout.set_debug_visible(true, blocked, field)

func build_rally_field(goal: Vector2) -> void:
	var source: Dictionary = Flow.build(layout, blocked, geometry, goal, true, Vector2.INF, PackedInt32Array(), [], 0.0, Units.max_collision_radius())
	var sz: Vector2i = source["size"]
	rally_samples = source["dirs"]
	rally_walk = source["walk"]
	rally_cols = sz.x
	rally_rows = sz.y
	rally_goal = goal
	if int(geometry.cost_at(goal)) > 1:
		_build_commit_field(goal)
	else:
		clear_commit_field()

func _build_commit_field(goal: Vector2) -> void:
	var sdist: PackedInt32Array = blocked_spawn_dist if blocked else open_spawn_dist
	var post_source: Dictionary = Flow.build(layout, blocked, geometry, Vector2.INF, true, goal, sdist, [], 0.0, Units.max_collision_radius())
	var sz: Vector2i = post_source["size"]
	commit_samples = post_source["dirs"]
	commit_walk = post_source["walk"]
	commit_cols = sz.x
	commit_rows = sz.y
	commit_goal = goal

func clear_rally_field() -> void:
	rally_goal = Vector2.INF
	rally_samples = PackedVector2Array()
	rally_walk = PackedByteArray()
	rally_cols = 0
	rally_rows = 0

func clear_commit_field() -> void:
	commit_goal = Vector2.INF
	commit_samples = PackedVector2Array()
	commit_walk = PackedByteArray()
	commit_cols = 0
	commit_rows = 0

func rally_flow_at(p: Vector2) -> Vector2:
	if rally_samples.is_empty():
		return Vector2.ZERO
	var dir := _sample_grid(rally_samples, rally_walk, rally_cols, rally_rows, p)
	if dir.length_squared() > 0.1:
		return dir
	var to_goal := rally_goal - p
	return to_goal.normalized() if to_goal.length_squared() > 0.01 else Vector2.ZERO

func commit_flow_at(p: Vector2) -> Vector2:
	if commit_samples.is_empty():
		return flow_at(p)
	var dir := _sample_grid(commit_samples, commit_walk, commit_cols, commit_rows, p)
	return dir if dir.length_squared() > 0.1 else flow_at(p)

func add_blocker(pos: Vector2, radius: float, engage: float = 0.0) -> int:
	var id := next_blocker_id
	next_blocker_id += 1
	var blocker := {"id": id, "pos": pos, "radius": radius, "engage": engage}
	blockers[id] = blocker
	blocker_items.append(blocker)
	blocker_positions.append(pos)
	blocker_radii.append(radius)
	blocker_reaches.append(engage)
	return id

func update_blocker(id: int, pos: Vector2) -> void:
	if not blockers.has(id):
		return
	blockers[id].pos = pos
	_sync_blocker_cache()
	for i in range(blocker_items.size()):
		if int(blocker_items[i].id) == id:
			blocker_positions[i] = pos
			return

func remove_blocker(id: int) -> void:
	if not blockers.has(id):
		return
	blockers.erase(id)
	_sync_blocker_cache()
	for i in range(blocker_items.size()):
		if int(blocker_items[i].id) == id:
			blocker_items.remove_at(i)
			blocker_positions.remove_at(i)
			blocker_radii.remove_at(i)
			blocker_reaches.remove_at(i)
			break

func clear_blockers() -> void:
	blockers.clear()
	blocker_items.clear()
	blocker_positions.clear()
	blocker_radii.clear()
	blocker_reaches.clear()
	next_blocker_id = 1

func _sync_blocker_cache() -> void:
	if blocker_positions.size() == blocker_items.size():
		return
	blocker_positions.resize(blocker_items.size())
	blocker_radii.resize(blocker_items.size())
	blocker_reaches.resize(blocker_items.size())
	for i in range(blocker_items.size()):
		var blocker: Dictionary = blocker_items[i]
		blocker_positions[i] = blocker.pos
		blocker_radii[i] = float(blocker.radius)
		blocker_reaches[i] = float(blocker.engage)

func blocker_engage(p: Vector2) -> Vector2:
	_sync_blocker_cache()
	var best := Vector2.INF
	var best_d := INF
	var count := blocker_positions.size()
	for i in range(count):
		var reach: float = blocker_reaches[i]
		if reach <= 0.0:
			continue
		var target: Vector2 = blocker_positions[i]
		if absf(p.x - target.x) > reach or absf(p.y - target.y) > reach:
			continue
		var d := p.distance_squared_to(target)
		if d <= reach * reach and d < best_d:
			if not geometry.contains(p.lerp(target, 0.35)) or not geometry.contains(p.lerp(target, 0.65)):
				continue
			best_d = d
			best = target
	return best

func eject_from_blockers(p: Vector2, radius: float) -> Vector2:
	_sync_blocker_cache()
	var push := Vector2.ZERO
	var hit := false
	var count := blocker_positions.size()
	for i in range(count):
		var min_d: float = blocker_radii[i] + radius + 0.5
		var bp: Vector2 = blocker_positions[i]
		var dx := p.x - bp.x
		var dy := p.y - bp.y
		if absf(dx) >= min_d or absf(dy) >= min_d:
			continue
		var d2 := dx * dx + dy * dy
		if d2 < min_d * min_d:
			hit = true
			if d2 > 0.001:
				var d := sqrt(d2)
				var s := (min_d - d) / d
				push.x += dx * s
				push.y += dy * s
			else:
				push.x -= min_d
	if not hit:
		return p
	var candidate := p + push
	if geometry.safe(candidate, radius):
		return candidate
	return p

func _safe(p: Vector2, radius: float = BALL_RADIUS) -> bool:
	if blocked and p.distance_squared_to(block_center) < (block_radius + radius) * (block_radius + radius):
		return false
	_sync_blocker_cache()
	var count := blocker_positions.size()
	for i in range(count):
		var r: float = blocker_radii[i] + radius
		var bp: Vector2 = blocker_positions[i]
		if absf(p.x - bp.x) < r and absf(p.y - bp.y) < r and p.distance_squared_to(bp) < r * r:
			return false
	return geometry.safe(p, radius)

func safe_fast(p: Vector2, radius: float = BALL_RADIUS) -> bool:
	if blocked and p.distance_squared_to(block_center) < (block_radius + radius) * (block_radius + radius):
		return false
	_sync_blocker_cache()
	var count := blocker_positions.size()
	for i in range(count):
		var r: float = blocker_radii[i] + radius
		var bp: Vector2 = blocker_positions[i]
		if absf(p.x - bp.x) < r and absf(p.y - bp.y) < r and p.distance_squared_to(bp) < r * r:
			return false
	var mw: int = geometry.mask_size.x
	var mh: int = geometry.mask_size.y
	var ax := int(p.x / Geometry.MASK_CELL)
	var ay := int(p.y / Geometry.MASK_CELL)
	# The precomputed mask is carved for a conservative 9px clearance, so it is
	# a safe fast path only for units up to FAST_SAFE_RADIUS. Larger units must
	# use the exact point-to-boundary distance test.
	if geometry.has_boundaries and radius <= Geometry.FAST_SAFE_RADIUS:
		if ax >= 0 and ay >= 0 and ax < mw and ay < mh and geometry.safe_mask[ay * mw + ax] != 0:
			return true
	return geometry.safe(p, radius)

func flow_at(p: Vector2) -> Vector2:
	var x := floori(p.x / SAMPLE)
	var y := floori(p.y / SAMPLE)
	if x < 0 or x >= sample_cols or y < 0:
		return Vector2.ZERO
	var i := y * sample_cols + x
	if i >= samples.size():
		return Vector2.ZERO
	if samples[i].length_squared() > 0.1:
		return samples[i]
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var nx := x + dx
			var ny := y + dy
			var n := ny * sample_cols + nx
			if nx >= 0 and nx < sample_cols and ny >= 0 and n < samples.size() and samples[n].length_squared() > 0.1:
				return samples[n]
	return Vector2.ZERO

const SLIDE_ANGLES := [-1.25, -0.85, -0.45, 0.45, 0.85, 1.25]

func slide_step(p: Vector2, motion: Vector2, radius: float, goal: Vector2) -> Vector2:
	var best := p
	var score := -INF
	for angle in SLIDE_ANGLES:
		var candidate := motion.rotated(angle) * cos(angle)
		if safe_fast(p + candidate, radius):
			var value := candidate.dot(goal)
			if value > score:
				score = value
				best = p + candidate
	return best

func relocate(p: Vector2) -> Vector2:
	var c := Vector2i(floori(p.x / Flow.CELL), floori(p.y / Flow.CELL))
	for radius in range(1, 12):
		var best := Vector2.INF
		var distance := INF
		for y in range(c.y - radius, c.y + radius + 1):
			for x in range(c.x - radius, c.x + radius + 1):
				var q := (Vector2(x, y) + Vector2.ONE * 0.5) * Flow.CELL
				if _safe(q) and p.distance_squared_to(q) < distance:
					distance = p.distance_squared_to(q)
					best = q
		if best != Vector2.INF:
			return best
	return spawn_position

func set_debug_visible(value: bool) -> void:
	layout.set_debug_visible(value, blocked, field)
