extends SceneTree

# Helper: prints road center points and off-road tower spots for defense markers.
const Geometry = preload("res://TerrainGeometry.gd")
const CELL := 12.0
const STEPS := [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	for map_path in ["res://maps/Outpost.tscn", "res://maps/BriarPass.tscn", "res://maps/Citadel.tscn"]:
		var map: Node2D = (load(map_path) as PackedScene).instantiate()
		root.add_child(map)
		await process_frame
		var layout = map
		var geometry := Geometry.new()
		geometry.build(layout.regions("Terrain"), layout.regions("Walls"), layout.map_size, false)
		var size := Vector2i(ceili(layout.map_size.x / CELL), ceili(layout.map_size.y / CELL))
		var walk := PackedByteArray()
		walk.resize(size.x * size.y)
		for y in range(size.y):
			for x in range(size.x):
				walk[y * size.x + x] = 1 if geometry.cost_at((Vector2(x, y) + Vector2.ONE * 0.5) * CELL) > 0 else 0
		var goal: Vector2 = layout.gate_position()
		var gx := clampi(int(goal.x / CELL), 0, size.x - 1)
		var dist := PackedInt32Array()
		dist.resize(size.x * size.y)
		dist.fill(-1)
		var queue := PackedInt32Array()
		for y in range(size.y):
			var i := y * size.x + gx
			if walk[i] != 0 and absf((y + 0.5) * CELL - goal.y) <= layout.gate_half_width:
				dist[i] = 0
				queue.append(i)
		var head := 0
		while head < queue.size():
			var i := queue[head]
			head += 1
			var x := i % size.x
			var y := int(i / size.x)
			for step in STEPS:
				var nx: int = x + step.x
				var ny: int = y + step.y
				if nx < 0 or ny < 0 or nx >= size.x or ny >= size.y:
					continue
				var n := ny * size.x + nx
				if walk[n] == 0 or dist[n] >= 0:
					continue
				dist[n] = dist[i] + 1
				queue.append(n)
		var start_pos: Vector2 = layout.spawn_position()
		var cur := Vector2i(clampi(int(start_pos.x / CELL), 0, size.x - 1), clampi(int(start_pos.y / CELL), 0, size.y - 1))
		var path: Array[Vector2] = []
		for guard in range(2000):
			path.append((Vector2(cur) + Vector2.ONE * 0.5) * CELL)
			var best := -1
			var bx := cur.x
			var by := cur.y
			for step in STEPS:
				var nx: int = cur.x + step.x
				var ny: int = cur.y + step.y
				if nx < 0 or ny < 0 or nx >= size.x or ny >= size.y:
					continue
				var n := ny * size.x + nx
				if dist[n] >= 0 and (best < 0 or dist[n] < best):
					best = dist[n]
					bx = nx
					by = ny
			if best <= 0:
				break
			cur = Vector2i(bx, by)
		print("== ", map_path, " path cells=", path.size())
		for f in [0.22, 0.38, 0.52, 0.66, 0.8]:
			var idx := clampi(int(path.size() * f), 1, path.size() - 2)
			var p: Vector2 = path[idx]
			var tangent := (path[idx + 2] - path[idx - 2]).normalized()
			var normal := Vector2(-tangent.y, tangent.x)
			var half := 0.0
			while half < 120.0 and geometry.safe(p + normal * (half + 6.0), 6.0):
				half += 6.0
			var tower_a := p + normal * (half + 22.0)
			var tower_b := p - normal * (half + 22.0)
			print("  f=", f, " center=", p.round(), " tangent=", tangent.snapped(Vector2.ONE * 0.01), " half=", half, " towerA=", tower_a.round(), " towerB=", tower_b.round(), " Aoffroad=", geometry.cost_at(tower_a) == 0, " Boffroad=", geometry.cost_at(tower_b) == 0)
		root.remove_child(map)
		map.free()
	quit()
