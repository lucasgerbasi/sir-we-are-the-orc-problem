@tool
extends RefCounted

const Geometry = preload("res://TerrainGeometry.gd")
const CELL := 12.0
const STEPS := [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]

static func build(layout, blocked: bool, geometry = null, goal_override: Vector2 = Vector2.INF, equal_cost: bool = false, banner_point: Vector2 = Vector2.INF, spawn_dist: PackedInt32Array = PackedInt32Array(), extra_blockers: Array = [], extra_blocker_padding: float = 0.0, clearance_radius: float = 0.0) -> Dictionary:
	if geometry == null:
		geometry = Geometry.new()
		geometry.build(layout.regions("Terrain"), layout.regions("Walls"), layout.map_size, false)
	var size := Vector2i(ceili(layout.map_size.x / CELL), ceili(layout.map_size.y / CELL))
	var total := size.x * size.y
	var walk := PackedByteArray()
	var cost := PackedByteArray()
	var dist := PackedInt32Array()
	var dirs := PackedVector2Array()
	walk.resize(total)
	cost.resize(total)
	dist.resize(total)
	dirs.resize(total)
	dist.fill(-1)
	var center: Vector2 = layout.block_center()
	var use_barrier: bool = banner_point != Vector2.INF and not spawn_dist.is_empty() and int(geometry.cost_at(banner_point)) > 1
	var banner_spawn_d := -1
	if use_barrier:
		var bx := clampi(int(banner_point.x / CELL), 0, size.x - 1)
		var by := clampi(int(banner_point.y / CELL), 0, size.y - 1)
		var bi := by * size.x + bx
		if bi < spawn_dist.size():
			banner_spawn_d = spawn_dist[bi]
		if banner_spawn_d < 0:
			use_barrier = false
	var barrier_r2 := 280.0 * 280.0
	for y in range(size.y):
		for x in range(size.x):
			var p := (Vector2(x, y) + Vector2.ONE * 0.5) * CELL
			var i := y * size.x + x
			var raw_c: int = geometry.cost_at(p)
			var c := 1 if (equal_cost and raw_c > 0) else raw_c
			# A walkable grid cell must leave room for the largest unit using this
			# field. Otherwise the route can run right along a wall even though the
			# unit's collision radius cannot physically fit there.
			if c > 0 and clearance_radius > 0.0 and not geometry.safe(p, clearance_radius):
				c = 0
			if blocked and p.distance_squared_to(center) < pow(layout.block_radius + 5.0, 2):
				c = 0
			# Optional moving obstacles are used by the Kingdom army's reverse
			# route. Blocking their current footprints in the field lets troops
			# plan around Knights/Wardens instead of repeatedly walking into them.
			if c > 0 and not extra_blockers.is_empty():
				for obstacle in extra_blockers:
					var obstacle_pos: Vector2 = obstacle.get("pos", Vector2.INF)
					var obstacle_radius := maxf(0.0, float(obstacle.get("radius", 0.0))) + maxf(0.0, extra_blocker_padding)
					if obstacle_pos != Vector2.INF and p.distance_squared_to(obstacle_pos) < obstacle_radius * obstacle_radius:
						c = 0
						break
			if c > 0 and use_barrier and raw_c == 1 and p.distance_squared_to(banner_point) <= barrier_r2:
				if i < spawn_dist.size() and spawn_dist[i] >= 0 and spawn_dist[i] < banner_spawn_d:
					c = 40
			walk[i] = 1 if c > 0 else 0
			cost[i] = c
	var has_goal := goal_override != Vector2.INF
	var goal: Vector2 = goal_override if has_goal else layout.gate_position()
	var gx := clampi(int(goal.x / CELL), 0, size.x - 1)
	var gy := clampi(int(goal.y / CELL), 0, size.y - 1)
	var queue := PackedInt32Array()
	var pending := PackedByteArray()
	pending.resize(total)
	if has_goal:
		for oy in range(-1, 2):
			for ox in range(-1, 2):
				var nx := gx + ox
				var ny := gy + oy
				if nx < 0 or ny < 0 or nx >= size.x or ny >= size.y:
					continue
				var i := ny * size.x + nx
				if walk[i] != 0:
					dist[i] = 0
					pending[i] = 1
					queue.append(i)
	else:
		for y in range(size.y):
			var i := y * size.x + gx
			if walk[i] != 0 and absf((y + 0.5) * CELL - goal.y) <= layout.gate_half_width:
				dist[i] = 0
				pending[i] = 1
				queue.append(i)
	var head := 0
	while head < queue.size():
		var i := queue[head]
		head += 1
		pending[i] = 0
		var x := i % size.x
		var y := int(i / size.x)
		var next_cost := dist[i] + int(cost[i])
		for step in STEPS:
			var nx: int = x + step.x
			var ny: int = y + step.y
			if nx < 0 or ny < 0 or nx >= size.x or ny >= size.y:
				continue
			var n := ny * size.x + nx
			if walk[n] == 0 or (dist[n] >= 0 and dist[n] <= next_cost):
				continue
			dist[n] = next_cost
			if pending[n] == 0:
				pending[n] = 1
				queue.append(n)
	for i in range(total):
		if dist[i] < 0:
			walk[i] = 0
	for y in range(size.y):
		for x in range(size.x):
			var i := y * size.x + x
			if walk[i] == 0:
				continue
			var d := Vector2.ZERO
			for oy in range(-1, 2):
				for ox in range(-1, 2):
					var nx := x + ox
					var ny := y + oy
					if (ox == 0 and oy == 0) or nx < 0 or ny < 0 or nx >= size.x or ny >= size.y:
						continue
					var n := ny * size.x + nx
					if walk[n] == 0 or (ox != 0 and oy != 0 and (walk[y * size.x + nx] == 0 or walk[ny * size.x + x] == 0)):
						continue
					if dist[n] < dist[i]:
						d += Vector2(ox, oy).normalized() * float(dist[i] - dist[n])
			dirs[i] = d.normalized() if dist[i] > 0 else Vector2.RIGHT
	return {"size": size, "walk": walk, "dirs": dirs, "distance": dist}
