extends SceneTree

# Run with: Godot --headless --path . --script res://tests/smoke_raid.gd
# Boots the main scene, opens the node tree, buys ranks, then runs a raid on
# every map to exercise towers, knights and the swarm without touching saves.

const ProgressScript = preload("res://Progression.gd")

func _init() -> void:
	call_deferred("_run")

func _spawn(level: int) -> Node:
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	main.save_progress = false
	main.start_level = level
	root.add_child(main)
	await process_frame
	await process_frame
	return main

func _run() -> void:
	var main = await _spawn(0)
	print("tree: ", ProgressScript.NODES.size(), " nodes, camp ready=", main.camp != null)
	main.progress.bank = 999
	main._open_camp()
	await process_frame
	var tree = main.camp
	for id in ["quick_feet", "runner_breeding", "tough_hide", "shield_breeding", "strong_jaws"]:
		tree.selected = id
		tree.refresh()
		tree._buy()
	print("tree: bought chain, owned=", main.progress.owned_node_count(), " ranks=", main.progress.owned_rank_count(), " scrap=", main.progress.bank)
	print("tree: hit test at quick_feet -> ", tree._node_at(tree._to_screen(ProgressScript.NODES["quick_feet"].pos)))
	print("tree: hit test at root -> '", tree._node_at(tree._to_screen(Vector2(800, 450))), "'")
	var probe := Vector2(700, 300)
	tree._zoom_at(Vector2(500, 300), 1.2)
	print("tree: zoom round trip ok=", tree._to_world(tree._to_screen(probe)).distance_to(probe) < 0.01)
	tree._refund()
	print("tree: after respec owned=", main.progress.owned_node_count(), " scrap=", main.progress.bank)
	main._close_camp()
	main.queue_free()
	await process_frame

	for level in [0, 1, 2]:
		main = await _spawn(level)
		main.progress.reserve = 80
		main.progress.deploy_count = -1
		main.stress_target = 0
		main._prepare_raid()
		var towers: int = main.defenses.towers.size()
		var knights: int = main.defenses.knights.size()
		main._start_raid()
		var min_hp := []
		var falls := 0
		for knight in main.defenses.knights:
			min_hp.append(float(knight.health_max))
			falls += 0
		for frame in range(1500):
			await physics_frame
			for i in range(main.defenses.knights.size()):
				var knight: Dictionary = main.defenses.knights[i]
				min_hp[i] = minf(float(min_hp[i]), float(knight.health))
		var alive := 0
		for knight in main.defenses.knights:
			if knight.alive:
				alive += 1
		print("map ", level, ": towers=", towers, " knights=", knights, " -> phase=", main.phase, " gate=", main.gate_hp, "/", main.raid_gate_max_hp, " goblins=", main.swarm.count, " knight_min_hp=", min_hp, " knight_kills=", main.defenses.knight_kills, " tower_kills=", main.defenses.tower_kills, " earned=", main.raid_earned)
		main.queue_free()
		await process_frame

	# Stress the Citadel with a huge army to see if knights die.
	main = await _spawn(2)
	main.progress.reserve = 4000
	main.progress.deploy_count = -1
	main.stress_target = 4000
	main._prepare_raid()
	main._start_raid()
	var closest := INF
	for frame in range(1500):
		await physics_frame
		for knight in main.defenses.knights:
			if knight.alive:
				var d: float = main.swarm.nearest_in_radius(knight.pos, 9999.0).distance_to(knight.pos)
				closest = minf(closest, d)
	var alive_stress := 0
	for knight in main.defenses.knights:
		if knight.alive:
			alive_stress += 1
	print("stress 4000 citadel: phase=", main.phase, " gate=", main.gate_hp, "/", main.raid_gate_max_hp, " goblins=", main.swarm.count, " knights_alive=", alive_stress, " blockers=", main.navigation.blockers.size(), " closest_goblin_to_knight=", snappedf(closest, 0.1), " tower_kills=", main.defenses.tower_kills, " knight_kills=", main.defenses.knight_kills)
	quit(0)
