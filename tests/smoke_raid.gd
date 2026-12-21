extends SceneTree

# Run with: Godot --headless --path . --script res://tests/smoke_raid.gd
# Boots the main scene, opens the War Camp, buys ranks, then runs a raid on
# every map to exercise towers, wardens, barracks and the swarm without touching saves.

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
	main._open_camp("campaign")
	await process_frame
	var tree = main.camp
	print("camp: tab=", tree.tab, " campaign cards=", tree.campaign_list.get_child_count())
	tree.set_tab("warband")
	print("camp: tab=", tree.tab, " warband visible=", tree.warband_scroll.visible)
	tree.set_tab("arsenal")
	for id in ["muster", "packed_camps", "scavengers", "greedy_hands", "gold_nose"]:
		tree.selected = id
		tree.refresh()
		tree._buy()
	print("tree: bought chain, owned=", main.progress.owned_node_count(), " ranks=", main.progress.owned_rank_count(), " scrap=", main.progress.bank)
	# Trophy nodes spend Trophies.
	main.progress.trophies = 5
	tree.selected = "rock_lobber"
	tree.refresh()
	tree._buy()
	print("tree: trophy node bought=", main.progress.has("rock_lobber"), " trophies=", main.progress.trophies)
	var arsenal_tree = tree.tree
	print("tree: hit test at Muster -> ", arsenal_tree._node_at(arsenal_tree._to_screen(ProgressScript.NODES["muster"].pos)))
	print("tree: hit test at root -> '", arsenal_tree._node_at(arsenal_tree._to_screen(Vector2(800, 450))), "'")
	var probe := Vector2(700, 300)
	arsenal_tree._zoom_at(Vector2(500, 300), 1.2)
	print("tree: zoom round trip ok=", arsenal_tree._to_world(arsenal_tree._to_screen(probe)).distance_to(probe) < 0.01)
	tree._refund()
	print("tree: after respec owned=", main.progress.owned_node_count(), " scrap=", main.progress.bank, " trophy unlocks kept=", main.progress.has("rock_lobber"))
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
		var wardens: int = main.defenses.wardens.size()
		main._start_raid()
		var min_hp := []
		var sum_swarm_ms := 0.0
		var sum_human_ms := 0.0
		var sum_def_ms := 0.0
		var sum_corpse_ms := 0.0
		var sum_fps := 0.0
		for warden in main.defenses.wardens:
			min_hp.append(float(warden.health_max))
		for frame in range(1500):
			await physics_frame
			sum_swarm_ms += main.swarm.sim_ms
			sum_human_ms += main.human_army.last_sim_ms
			sum_def_ms += main.defenses.sim_ms
			if main.corpses != null:
				sum_corpse_ms += main.corpses.sim_ms
			sum_fps += Engine.get_frames_per_second()
			for i in range(main.defenses.wardens.size()):
				var warden: Dictionary = main.defenses.wardens[i]
				min_hp[i] = minf(float(min_hp[i]), float(warden.health))
		print("map ", level, ": towers=", towers, " wardens=", wardens, " humans=", main.human_army.count, " humans_spawned=", main.human_army.spawned_total, " royal_favor=", main.kingdom.favor, " favor_spent=", main.kingdom.favor_spent, " -> phase=", main.phase, " gate=", main.gate_hp, "/", main.raid_gate_max_hp, " goblins=", main.swarm.count, " warden_min_hp=", min_hp, " knight_kills=", main.defenses.knight_kills, " tower_kills=", main.defenses.tower_kills, " earned=", main.raid_earned, " avg_fps=", snappedf(sum_fps / 1500.0, 0.1), " avg_ms swarm=", snappedf(sum_swarm_ms / 1500.0, 0.01), " human=", snappedf(sum_human_ms / 1500.0, 0.01), " defenses=", snappedf(sum_def_ms / 1500.0, 0.01), " corpses=", snappedf(sum_corpse_ms / 1500.0, 0.01))
		main.queue_free()
		await process_frame

	# Stress the Citadel with a huge army to see if wardens die.
	main = await _spawn(2)
	main.progress.reserve = 4000
	main.progress.deploy_count = -1
	main.stress_target = 4000
	main._prepare_raid()
	main._start_raid()
	var closest := INF
	var sum_swarm_ms := 0.0
	var sum_swarm_upload_ms := 0.0
	var sum_human_ms := 0.0
	var sum_def_ms := 0.0
	var sum_corpse_ms := 0.0
	var sum_corpse_upload_ms := 0.0
	var sum_fps := 0.0
	for frame in range(1500):
		await physics_frame
		sum_swarm_ms += main.swarm.sim_ms
		sum_swarm_upload_ms += main.swarm.upload_ms
		sum_human_ms += main.human_army.last_sim_ms
		sum_def_ms += main.defenses.sim_ms
		if main.corpses != null:
			sum_corpse_ms += main.corpses.sim_ms
			sum_corpse_upload_ms += main.corpses.upload_ms
		sum_fps += Engine.get_frames_per_second()
		for warden in main.defenses.wardens:
			if warden.alive:
				var near: Vector2 = main.swarm.nearest_in_radius(warden.pos, 9999.0)
				if near != Vector2.INF:
					closest = minf(closest, near.distance_to(warden.pos))
	var alive_stress := 0
	for warden in main.defenses.wardens:
		if warden.alive:
			alive_stress += 1
	print("stress 4000 citadel: phase=", main.phase, " gate=", main.gate_hp, "/", main.raid_gate_max_hp, " goblins=", main.swarm.count, " humans=", main.human_army.count, " humans_spawned=", main.human_army.spawned_total, " favor_spent=", main.kingdom.favor_spent, " human_sim_ms=", snappedf(main.human_army.last_sim_ms, 0.01), " royal_favor=", main.kingdom.favor, " wardens_alive=", alive_stress, " blockers=", main.navigation.blockers.size(), " closest_goblin_to_warden=", snappedf(closest, 0.1), " tower_kills=", main.defenses.tower_kills, " knight_kills=", main.defenses.knight_kills)
	print("stress perf avg: fps=", snappedf(sum_fps / 1500.0, 0.1), " swarm_sim_ms=", snappedf(sum_swarm_ms / 1500.0, 0.01), " swarm_upload_ms=", snappedf(sum_swarm_upload_ms / 1500.0, 0.01), " human_sim_ms=", snappedf(sum_human_ms / 1500.0, 0.01), " defenses_sim_ms=", snappedf(sum_def_ms / 1500.0, 0.01), " corpses_sim_ms=", snappedf(sum_corpse_ms / 1500.0, 0.01), " corpses_upload_ms=", snappedf(sum_corpse_upload_ms / 1500.0, 0.01))
	quit(0)
