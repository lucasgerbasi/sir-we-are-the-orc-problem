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
	print("tree: hit test at Muster -> ", tree._node_at(tree._to_screen(ProgressScript.NODES["muster"].pos)))
	print("tree: hit test at root -> '", tree._node_at(tree._to_screen(Vector2(800, 450))), "'")
	var probe := Vector2(700, 300)
	tree._zoom_at(Vector2(500, 300), 1.2)
	print("tree: zoom round trip ok=", tree._to_world(tree._to_screen(probe)).distance_to(probe) < 0.01)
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
		for warden in main.defenses.wardens:
			min_hp.append(float(warden.health_max))
		for frame in range(1500):
			await physics_frame
			for i in range(main.defenses.wardens.size()):
				var warden: Dictionary = main.defenses.wardens[i]
				min_hp[i] = minf(float(min_hp[i]), float(warden.health))
		print("map ", level, ": towers=", towers, " wardens=", wardens, " humans=", main.human_army.count, " humans_spawned=", main.human_army.spawned_total, " royal_favor=", main.kingdom.favor, " favor_spent=", main.kingdom.favor_spent, " -> phase=", main.phase, " gate=", main.gate_hp, "/", main.raid_gate_max_hp, " goblins=", main.swarm.count, " warden_min_hp=", min_hp, " knight_kills=", main.defenses.knight_kills, " tower_kills=", main.defenses.tower_kills, " earned=", main.raid_earned)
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
	for frame in range(1500):
		await physics_frame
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
	quit(0)
