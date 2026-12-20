extends SceneTree

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	main.save_progress = false
	main.start_level = 0
	root.add_child(main)
	await process_frame
	await process_frame
	main.progress.reserve = 340
	main.progress.deploy_count = 340
	main._prepare_raid()
	main._start_raid()
	var sw = main.swarm
	for f in range(240):
		sw._physics_process(1.0 / 30.0)
	print("count=", sw.count, " spawned=", sw.spawned)
	var a := Time.get_ticks_usec()
	for k in range(20):
		sw._solve_crowd()
	print("solve_crowd ms=", float(Time.get_ticks_usec() - a) / 20000.0)
	a = Time.get_ticks_usec()
	for k in range(20):
		sw._rebuild_hash()
	print("rebuild_hash ms=", float(Time.get_ticks_usec() - a) / 20000.0)
	a = Time.get_ticks_usec()
	for k in range(20):
		for i in range(sw.count):
			var p: Vector2 = sw.positions[i]
			if main.navigation._safe(p, 5.5):
				var fl: Vector2 = main.navigation.flow_at(p)
				main.navigation.blocker_engage(p)
				var desired: Vector2 = fl * sw.speeds[i]
				var v: Vector2 = sw.velocities[i].move_toward(desired, 1.0 / 30.0 * 420.0)
				var nxt: Vector2 = p + v / 30.0
				if not main.navigation._safe(nxt, 5.5):
					main.navigation.slide_step(p, nxt - p, 5.5, fl)
	print("movement loop ms=", float(Time.get_ticks_usec() - a) / 20000.0)
	# distribution: how many in each 11px hash cell
	var max_per_cell := 0
	var occupied := 0
	for h in range(sw.hash_heads.size()):
		var n := 0
		var b: int = sw.hash_heads[h]
		while b >= 0:
			n += 1
			b = sw.hash_next[b]
		if n > 0:
			occupied += 1
		max_per_cell = maxi(max_per_cell, n)
	print("occupied cells=", occupied, " max_per_cell=", max_per_cell)
	main.queue_free()
	quit(0)
