@tool
extends RefCounted

const Geometry = preload("res://TerrainGeometry.gd")
const CELL := 12.0
const STEPS := [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]

static func build(layout, blocked: bool, geometry = null) -> Dictionary:
	if geometry == null:
		geometry = Geometry.new()
		geometry.build(layout.regions("Roads"), layout.regions("Walls"), layout.map_size, false)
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
	for y in range(size.y):
		for x in range(size.x):
			var p := (Vector2(x, y) + Vector2.ONE * 0.5) * CELL
			var i := y * size.x + x
			var c: int = geometry.cost_at(p)
			if blocked and p.distance_squared_to(center) < pow(layout.block_radius + 5.0, 2):
				c = 0
			walk[i] = 1 if c > 0 else 0
			cost[i] = c
	var goal: Vector2 = layout.gate_position()
	var gx := clampi(int(goal.x / CELL), 0, size.x - 1)
	var queue := PackedInt32Array()
	var pending := PackedByteArray()
	pending.resize(total)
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
