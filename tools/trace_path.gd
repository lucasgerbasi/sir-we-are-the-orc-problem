extends SceneTree

# Helper: traces the real goblin flow path from spawn to gate for each map and
# prints center points plus free space on each side (for placing defenders).

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	for level in [0, 1, 2]:
		var main = (load("res://main.tscn") as PackedScene).instantiate()
		main.save_progress = false
		main.start_level = level
		root.add_child(main)
		await process_frame
		await process_frame
		var nav = main.navigation
		var p: Vector2 = nav.spawn_position
		var path: Array[Vector2] = [p]
		for step in range(1200):
			var flow: Vector2 = nav.flow_at(p)
			if flow.length_squared() < 0.1:
				break
			var next: Vector2 = p + flow.normalized() * 6.0
			if not nav._safe(next, 5.5):
				next = nav.slide_step(p, (next - p), 5.5, flow)
				if next == p:
					break
			path.append(next)
			p = next
			if p.x >= nav.gate_position.x - 17.0 and absf(p.y - nav.gate_position.y) <= nav.gate_half_width:
				break
		var total := 0.0
		var distances: Array[float] = [0.0]
		for i in range(1, path.size()):
			total += path[i - 1].distance_to(path[i])
			distances.append(total)
		print("== level ", level, " path_len=", snappedf(total, 1.0), " end=", p.round(), " gate=", nav.gate_position.round())
		for f in [0.25, 0.35, 0.45, 0.55, 0.62, 0.7, 0.78]:
			var want: float = total * float(f)
			var idx := 0
			for i in range(path.size()):
				if distances[i] >= want:
					idx = i
					break
			var c: Vector2 = path[idx]
			var ahead: Vector2 = path[mini(path.size() - 1, idx + 4)]
			var behind: Vector2 = path[maxi(0, idx - 4)]
			var tangent := (ahead - behind).normalized()
			var normal := Vector2(-tangent.y, tangent.x)
			var plus := 0.0
			while plus < 130.0 and nav._safe(c + normal * (plus + 6.0), 6.0):
				plus += 6.0
			var minus := 0.0
			while minus < 130.0 and nav._safe(c - normal * (minus + 6.0), 6.0):
				minus += 6.0
			print("  f=", f, " p=", c.round(), " free+=", plus, " free-=", minus, " A=", (c + normal * (plus + 22.0)).round(), " B=", (c - normal * (minus + 22.0)).round(), " Aok=", nav._safe(c + normal * (plus + 22.0) + tangent * 40.0, 6.0), " Bok=", nav._safe(c - normal * (minus + 22.0) + tangent * 40.0, 6.0))
		main.queue_free()
		await process_frame
	quit(0)
