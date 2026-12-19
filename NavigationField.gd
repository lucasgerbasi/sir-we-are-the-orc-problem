extends Node

const Flow = preload("res://FlowField.gd")
const Layout = preload("res://MapLayout.gd")
const Geometry = preload("res://TerrainGeometry.gd")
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
var gate_position := Vector2.ZERO
var spawn_position := Vector2.ZERO
var gate_half_width := 68.0
var blockers: Array[Dictionary] = []
var block_center := Vector2.ZERO
var block_radius := 65.0

func _ready() -> void:
	gate_position = layout.gate_position()
	spawn_position = layout.spawn_position()
	gate_half_width = layout.gate_half_width
	block_center = layout.block_center()
	block_radius = layout.block_radius
	map_size = layout.map_size
	var walls := layout.regions("Walls")
	geometry.build(layout.regions("Roads"), walls, map_size)
	open_field = Flow.build(layout, false, geometry)
	blocked_field = Flow.build(layout, true, geometry)
	open_samples = _bake_samples(open_field)
	blocked_samples = _bake_samples(blocked_field)
	_apply_field(false)

func _bake_samples(source: Dictionary) -> PackedVector2Array:
	var grid_size: Vector2i = source["size"]
	var grid_walk: PackedByteArray = source["walk"]
	var dirs: PackedVector2Array = source["dirs"]
	var cols := grid_size.x * 4
	var rows := grid_size.y * 4
	var output := PackedVector2Array()
	output.resize(cols * rows)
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
			output[y * cols + x] = direction.normalized()
	return output

func _apply_field(value: bool) -> void:
	blocked = value
	field = blocked_field if blocked else open_field
	samples = blocked_samples if blocked else open_samples
	sample_cols = int(field["size"].x) * 4

func set_blocked(value: bool) -> void:
	if blocked == value:
		return
	_apply_field(value)
	if layout.show_flow_arrows:
		layout.set_debug_visible(true, blocked, field)

func add_blocker(pos: Vector2, radius: float, engage: float = 0.0) -> void:
	blockers.append({"pos": pos, "radius": radius, "engage": engage})

# Returns the blocker that goblins near p should attack, or Vector2.INF.
func blocker_engage(p: Vector2) -> Vector2:
	var best := Vector2.INF
	var best_d := INF
	for blocker in blockers:
		var reach: float = float(blocker.get("engage", 0.0))
		if reach <= 0.0:
			continue
		var d := p.distance_squared_to(blocker.pos)
		if d <= reach * reach and d < best_d:
			best_d = d
			best = blocker.pos
	return best

func remove_blocker(pos: Vector2) -> void:
	for i in range(blockers.size() - 1, -1, -1):
		if blockers[i].pos.distance_squared_to(pos) < 0.01:
			blockers.remove_at(i)

func clear_blockers() -> void:
	blockers.clear()

func _safe(p: Vector2, radius: float = BALL_RADIUS) -> bool:
	if blocked and p.distance_squared_to(block_center) < (block_radius + radius) * (block_radius + radius):
		return false
	for blocker in blockers:
		if p.distance_squared_to(blocker.pos) < (float(blocker.radius) + radius) * (float(blocker.radius) + radius):
			return false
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
	# A cell near a curved edge can interpolate to zero. Steer to the
	# nearest reachable sample instead of leaving the goblin at the entrance.
	var best := Vector2.INF
	var best_d := INF
	var best_direction := Vector2.ZERO
	for dy in range(-5, 6):
		for dx in range(-5, 6):
			var nx := x + dx
			var ny := y + dy
			var n := ny * sample_cols + nx
			if nx < 0 or nx >= sample_cols or ny < 0 or n >= samples.size() or samples[n].length_squared() < 0.1:
				continue
			var q := (Vector2(nx, ny) + Vector2.ONE * 0.5) * SAMPLE
			var d := p.distance_squared_to(q)
			if d < best_d and _safe(q):
				best_d = d
				best = q
				best_direction = samples[nx + ny * sample_cols]
	if best == Vector2.INF:
		return Vector2.ZERO
	return (best - p).normalized() if best_d > SAMPLE * SAMPLE else best_direction

func slide_step(p: Vector2, motion: Vector2, radius: float, goal: Vector2) -> Vector2:
	var best := p
	var score := -INF
	for angle in [-1.25, -0.85, -0.45, 0.45, 0.85, 1.25]:
		var candidate := motion.rotated(angle) * cos(angle)
		if _safe(p + candidate, radius):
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
