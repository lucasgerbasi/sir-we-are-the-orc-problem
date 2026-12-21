extends SceneTree

# Run with: Godot --headless --path . --script res://tests/run_tests.gd
# Uses a separate save file so it never touches the player's real progress.

const ProgressScript = preload("res://Progression.gd")
const Abilities = preload("res://Abilities.gd")
const FlowField = preload("res://FlowField.gd")
const TerrainGeometry = preload("res://TerrainGeometry.gd")
const NavigationFieldScript = preload("res://NavigationField.gd")
const TerrainRegionScript = preload("res://TerrainRegion.gd")
const MapLayoutScript = preload("res://MapLayout.gd")
const Units = preload("res://Units.gd")
const HumanUnits = preload("res://HumanUnits.gd")
const SwarmScript = preload("res://Swarm.gd")
const KingdomDirectorScript = preload("res://KingdomDirector.gd")
const DefensesScript = preload("res://Defenses.gd")

var failures := 0

func check(condition: bool, message: String) -> void:
	if condition:
		print("  ok   ", message)
	else:
		failures += 1
		print("  FAIL ", message)

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	_test_tree_rules()
	_test_unit_registry()
	_test_sapper_registry()
	_test_human_unit_registry()
	_test_terrain_geometry_foundation()
	await _test_human_army_and_kingdom_credit()
	_test_debug_cheats()
	_test_kingdom_economy()
	_test_save_roundtrip()
	_test_sapper_roster_across_maps()
	await _test_flow_field()
	await _test_warden_aim()
	await _test_swarm_hash_removal()
	await _test_sapper_detonation()
	await _test_raid_hud()
	await _test_banner_and_camp()
	await _test_reported_fixes()
	await _test_warboss_and_horde()
	print("")
	if failures == 0:
		print("ALL TESTS PASSED")
	else:
		print("%d TEST(S) FAILED" % failures)
	quit(1 if failures > 0 else 0)

func _test_tree_rules() -> void:
	print("Progression: tree rules, numbers economy and trophies")
	var p: ProgressScript = ProgressScript.new()
	p.save_path = "user://test_progress.cfg"
	p.enabled = true
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p.save_path))
	p.load_state(true)
	check(p.bank == 0 and p.ranks.is_empty() and p.reserve == 5, "new player starts with an empty camp and 5 Reserve points")
	check(p.trophies == 0, "new player starts with no Trophies")
	check(p.loadout.size() == 3 and p.loadout[0] == "rally_banner" and p.loadout[1] == "" and p.loadout[2] == "", "new player starts with only Rally Banner equipped")
	check(p.ability_unlocked("rally_banner") and not p.ability_unlocked("rock_lobber") and not p.ability_unlocked("warboss"), "only the starter verb is unlocked")
	check(not p.set_loadout_slot(1, "warboss"), "locked verbs cannot be equipped")
	check(p.recruit_cost() == 10 and p.recruit_amount() == 5, "recruiting 5 Reserve points costs 10 Scrap at the start")
	check(not p.can_buy_node("muster"), "cannot buy without Scrap")
	p.bank = 1000
	check(not p.can_buy_node("packed_camps"), "a child node needs its parent owned first")
	check(p.node_cost("muster") == 10, "first rank costs base cost")
	check(p.buy_node("muster"), "buy Horde root major with Scrap")
	check(p.node_rank("muster") == 1 and p.has("muster"), "rank is stored")
	check(not p.can_buy_node("muster"), "max rank blocks more buys")
	check(p.recruit_amount() == 7, "Muster adds 2 Reserve points per recruit order")
	check(p.buy_node("packed_camps"), "buy minor rank 1")
	check(p.buy_node("packed_camps"), "buy minor rank 2")
	check(p.bank == 1000 - 10 - 6 - 12, "rank prices grow with rank")
	check(p.recruit_amount() == 9, "Pack Camps adds +1 Reserve point per recruit order per rank")
	check(p.buy_node("unknown_node") == false, "unknown node is rejected")
	# Horde growth is numbers and economy, never flat base-goblin stat buffs.
	check(p.buy_node("spoils_of_war") and p.victory_reserve_bonus() == 2, "Spoils of War adds 2 Reserve points per victory")
	check(p.buy_node("tribal_alliance") and p.victory_reserve_bonus() == 5, "Tribal Alliance stacks another 3 Reserve points")
	check(p.buy_node("camp_kitchens") and p.victory_reserve_bonus() == 6, "Camp Kitchens adds +1 Reserve point per rank")
	# Scrap branch: raid-end and defender-hitting income.
	check(p.buy_node("scavengers") and is_equal_approx(p.reward_multiplier(), 1.25), "Scavengers adds 25% raid-end Scrap")
	check(p.buy_node("greedy_hands") and p.buy_node("greedy_hands") and is_equal_approx(p.reward_multiplier(), 1.35), "Greedy Hands adds +5% per rank")
	check(p.buy_node("gold_nose") and is_equal_approx(p.reward_multiplier(), 1.45), "Gold Nose adds +10% raid-end Scrap")
	check(p.buy_node("battle_tax") and is_equal_approx(p.defender_scrap_multiplier(), 2.0), "Battle Tax doubles defender Scrap drops")
	check(p.buy_node("war_chest") and p.buy_node("war_chest") and p.victory_scrap_bonus() == 8, "War Chest pays +4 flat Scrap per victory per rank")
	# Command branch: verb cooldowns and Banner tuning.
	check(p.buy_node("cunning") and is_equal_approx(p.cooldown_multiplier(), 0.85), "Cunning cuts ability cooldowns by 15%")
	check(p.buy_node("quick_commands") and p.buy_node("quick_commands") and is_equal_approx(p.cooldown_multiplier(), 0.75), "Quick Commands cuts cooldowns 5% per rank")
	check(p.buy_node("tall_banner") and is_equal_approx(p.banner_duration_bonus(), 2.0) and is_equal_approx(p.banner_radius_multiplier(), 1.15), "Tall Banner lengthens and widens the rally circle")
	var bank_before := p.bank
	p.respec()
	check(p.ranks.is_empty() and p.bank > bank_before, "respec refunds all spent Scrap")
	check(is_equal_approx(p.reward_multiplier(), 1.0) and p.victory_scrap_bonus() == 0 and p.victory_reserve_bonus() == 0, "respec clears Scrap and victory bonuses")
	check(is_equal_approx(p.cooldown_multiplier(), 1.0) and p.banner_duration_bonus() == 0.0 and p.recruit_amount() == 5, "respec clears cooldowns, Banner tuning and recruit batch")
	# Recruiting gets pricier as the reserve grows; Cheap Recruits trims it.
	p.reserve = 55
	check(p.recruit_cost() == 15, "recruiting costs more once the reserve passes 50")
	p._set_rank("cheap_recruits", 1)
	check(p.recruit_cost() == 10, "Cheap Recruits lowers the recruit cost by 1 Scrap each")
	p.bank = 9
	check(not p.buy_reserve(), "recruiting is refused when Scrap is short")
	p.bank = 10
	check(p.buy_reserve() and p.reserve == 60 and p.bank == 0, "recruiting adds 5 Reserve points for the listed price")
	# Trophy nodes cost Trophies, not Scrap, and are permanent unlocks.
	p._set_rank("cheap_recruits", 0)
	p.bank = 500
	p.trophies = 0
	check(not p.can_buy_node("rock_lobber"), "trophy node cannot be bought with Scrap")
	p.trophies = 2
	check(p.node_currency("tank_orc") == "trophy" and p.can_buy_node("tank_orc"), "Tank Orc is a direct Trophy unlock")
	check(p.buy_node("tank_orc") and p.trophies == 0 and p.has("tank_orc"), "buying Tank Orc spends Trophies and permanently unlocks it")
	check(p.set_tank_orc_cap(3) and p.selected_tank_orc_count(60) == 3 and p.selected_goblin_count(60) == 0, "Tank Orcs spend 20 Reserve each from the shared raid budget")
	var all_tank_comp := p.selected_composition(60)
	check(int(all_tank_comp[Units.TANK_ORC]) == 3 and int(all_tank_comp[Units.GOBLIN]) == 0, "raid composition reports the selected specialist and regular unit counts")
	p.set_tank_orc_cap(1)
	check(p.selected_tank_orc_count(60) == 1 and p.selected_goblin_count(60) == 40 and p.selected_unit_count(60) == 41, "one Tank Orc costs the same Reserve as twenty Goblins")
	check(not p.ability_unlocked("tank_orc") and not p.set_loadout_slot(1, "tank_orc"), "Tank Orc cannot be equipped as an ability")
	p.trophies = 2
	check(p.node_currency("sapper") == "trophy" and p.can_buy_node("sapper"), "Sapper is a direct Trophy unlock")
	check(p.buy_node("sapper") and p.has("sapper") and p.trophies == 0, "buying Sapper spends Trophies and permanently unlocks it")
	check(p.sapper_cap == 1, "new Sapper Trophy unlock immediately grants one hireable Warband slot without F7")
	check(p.set_sapper_cap(2) and p.selected_sapper_count(60) == 2 and p.selected_goblin_count(60) == 24, "Sappers spend 8 Reserve each after Tank Orc allocation")
	var mixed_comp := p.selected_composition(60)
	check(int(mixed_comp[Units.SAPPER]) == 2 and int(mixed_comp[Units.TANK_ORC]) == 1 and int(mixed_comp[Units.GOBLIN]) == 24, "Warband composition combines all registered unit types")
	p.trophies = 2
	check(p.node_currency("rock_lobber") == "trophy" and p.can_buy_node("rock_lobber"), "trophy node costs Trophies")
	check(p.buy_node("rock_lobber") and p.trophies == 0 and p.has("rock_lobber") and p.bank == 500, "buying a trophy node spends only Trophies")
	check(p.ability_unlocked("rock_lobber") and not p.ability_unlocked("warboss"), "trophy node unlocks its verb")
	check(not p.can_buy_node("warboss"), "warboss needs rock_lobber and 3 Trophies")
	p.trophies = 3
	check(p.buy_node("warboss"), "warboss unlocks after rock_lobber")
	p.trophies = 4
	check(p.buy_node("call_horde"), "call horde unlocks after warboss")
	check(p.unlocked_abilities().size() == 4, "all four verbs are unlocked")
	check(p.buy_node("warboss_roar") and is_equal_approx(p.warboss_duration_bonus(), 3.0), "Warboss Roar extends Waaagh! by 3 seconds")
	check(p.buy_node("war_horn") and p.call_horde_bonus() == 15, "War Horn adds 15 goblins to Call Horde")
	# Respec only refunds Scrap upgrades; trophy unlocks stay.
	p.respec()
	check(p.has("tank_orc") and p.has("rock_lobber") and p.has("warboss") and p.has("call_horde"), "respec keeps permanent Trophy unlocks")
	check(not p.has("warboss_roar") and not p.has("war_horn"), "respec clears Scrap-bought verb tuning")
	# Loadout selection prevents duplicates and locked ids.
	check(p.set_loadout_slot(1, "rock_lobber") and p.loadout[1] == "rock_lobber", "unlocked verb fills a loadout slot")
	check(p.set_loadout_slot(2, "warboss") and p.loadout[2] == "warboss", "second slot holds another verb")
	check(p.set_loadout_slot(0, "rock_lobber") and p.loadout[0] == "rock_lobber" and p.loadout[1] == "", "equipping a verb moves it out of its old slot")
	check(not p.set_loadout_slot(3, "call_horde") and not p.set_loadout_slot(-1, "call_horde"), "out-of-range slots are rejected")
	check(p.set_loadout_slot(0, ""), "a loadout slot can be cleared")
	# Trophies come from first clears and challenge medals.
	var r: ProgressScript = ProgressScript.new()
	r.save_path = "user://test_rewards.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(r.save_path))
	r.load_state(true)
	var reward: Dictionary = r.record_victory(0, {"time": 30.0, "deployed": 30, "fallen": 50})
	check(int(reward.trophies) == 3 and r.trophies == 3, "first clear plus both challenge medals pays 3 Trophies")
	check(r.is_cleared(0) and r.unlocked_level == 1, "clearing a map records it and unlocks the next")
	check(r.medal_earned("outpost_swift") and r.medal_earned("outpost_small"), "challenge medals are stored")
	var again: Dictionary = r.record_victory(0, {"time": 30.0, "deployed": 30, "fallen": 50})
	check(int(again.trophies) == 0, "replaying a cleared map pays no duplicate Trophies")
	var plain: Dictionary = r.record_victory(1, {"time": 90.0, "deployed": 100, "fallen": 40})
	check(int(plain.trophies) == 1 and not r.medal_earned("briar_swift") and not r.medal_earned("briar_clean"), "missing both medals only pays the 1 clear Trophy")
	check(r.trophies == 4, "Trophies accumulate")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(r.save_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p.save_path))


func _test_unit_registry() -> void:
	print("Units: data registry and spawn definitions")
	var ids := Units.all_ids()
	var goblin := Units.get_definition(Units.GOBLIN)
	var tank := Units.get_definition(Units.TANK_ORC)
	var archer := Units.get_definition(Units.GOBLIN_ARCHER)
	check(ids.has(Units.GOBLIN) and ids.has(Units.TANK_ORC) and ids.has(Units.SAPPER) and ids.has(Units.GOBLIN_ARCHER), "unit registry exposes stable IDs for Goblin, Tank Orc, Sapper and Goblin Archer")
	check(Units.has_definition(Units.TANK_ORC) and not Units.has_definition(999), "Tank Orc resolves and unknown IDs are rejected")
	check(float(goblin.get("max_health", 0.0)) == 1.0 and float(goblin.get("gate_damage", 0.0)) == 1.0 and float(goblin.get("combat_damage", 0.0)) == 1.0, "Goblin baseline stats remain unchanged")
	check(float(tank.get("max_health", 0.0)) >= 10.0 and float(tank.get("aggro_weight", 0.0)) > 1.0, "Tank Orc has high health and defender aggro priority")
	check(Units.reserve_cost(Units.GOBLIN) == 1 and Units.reserve_cost(Units.TANK_ORC) == 20 and Units.reserve_cost(Units.GOBLIN_ARCHER) == 12, "unit definitions price Goblins, Tank Orcs and Goblin Archers in shared Reserve points")
	check(float(archer.get("max_health", 0.0)) <= 3.0 and (int(archer.get("traits", 0)) & Units.TRAIT_RANGED_SIEGE) != 0, "Goblin Archer is a fragile ranged siege specialist")
	check(SwarmScript.ARCHER_RANGE >= 420.0 and SwarmScript.ARCHER_RANGE <= 520.0, "Goblin Archers have a useful but non-map-dominating tower range")
	check(DefensesScript.GOBLIN_ARCHER_ARROW_LIFETIME >= SwarmScript.ARCHER_RANGE / DefensesScript.GOBLIN_ARCHER_ARROW_SPEED, "Goblin Archer arrows live long enough to reach maximum-range tower targets")
	check(Units.max_collision_radius() >= float(tank.collision_radius), "registry reports the broadphase radius requirement")

func _test_sapper_registry() -> void:
	print("Units: Sapper definition")
	var definition := Units.get_definition(Units.SAPPER)
	check(not definition.is_empty() and Units.reserve_cost(Units.SAPPER) == 8, "Sapper is registered and costs 8 Reserve")
	var traits := int(definition.get("traits", 0))
	check((traits & Units.TRAIT_IGNORE_BANNER) != 0 and (traits & Units.TRAIT_EXPLODES_ON_DEATH) != 0 and (traits & Units.TRAIT_SEEKS_DEFENDERS) != 0 and (traits & Units.TRAIT_ARMORED) != 0, "Sapper has Banner immunity, defender seeking, death explosion and one-shot protection traits")
	check(float(definition.get("max_health", 0.0)) >= 4.0 and float(definition.get("move_speed_max", 999.0)) <= 90.0 and float(definition.get("aggro_weight", 1.0)) < 1.0, "Sapper is sturdier, trails Goblins and remains a low-priority tower target")
	check(SwarmScript.SAPPER_FUSE_START_RADIUS <= SwarmScript.SAPPER_APPROACH_STOP_DISTANCE, "Sapper fuse starts only after reaching its actual approach point")
	var legacy_progress: ProgressScript = ProgressScript.new()
	legacy_progress.skills.append("sapper")
	check(legacy_progress.has("sapper"), "legacy Sapper skills entries still count as unlocked when rank data is absent")


func _test_human_unit_registry() -> void:
	print("Kingdom: human unit definitions")
	var levy: Dictionary = HumanUnits.get_definition(HumanUnits.LEVY)
	var men_at_arms: Dictionary = HumanUnits.get_definition(HumanUnits.MEN_AT_ARMS)
	check(not levy.is_empty() and float(levy.get("max_health", 0.0)) > 0.0, "Militia/Levy has a valid unit definition")
	check(not men_at_arms.is_empty() and float(men_at_arms.get("max_health", 0.0)) > float(levy.get("max_health", 0.0)), "Men-at-Arms are tougher than Militia/Levies")
	check(float(levy.get("aggro_range", 0.0)) >= 130.0 and float(men_at_arms.get("aggro_range", 0.0)) >= 170.0, "Kingdom troops scan far enough ahead to intercept Goblins before they reach the Gate")


func _test_human_army_and_kingdom_credit() -> void:
	print("Kingdom: reverse-flow army spawn and kill attribution")
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	main.save_progress = false
	main.start_level = 0
	root.add_child(main)
	await process_frame
	await process_frame
	main.kingdom.start_raid()
	main.swarm.clear_swarm()
	main.swarm.running = true
	var route_spawn: Vector2 = main.swarm.to_local(main.navigation.layout.to_global(main.navigation.spawn_position))
	var route_gate: Vector2 = main.swarm.to_local(main.navigation.layout.to_global(main.navigation.gate_position))
	var route_axis := route_gate - route_spawn
	var threat_back_uid: int = main.swarm._append_unit(route_spawn + route_axis * 0.25, Units.GOBLIN)
	var threat_front_uid: int = main.swarm._append_unit(route_spawn + route_axis * 0.75, Units.GOBLIN)
	var threat_center: Vector2 = route_spawn + route_axis * 0.5
	var selected_threat: int = main.swarm.best_gate_threat_uid(threat_center, route_axis.length() * 0.3, route_spawn, route_gate)
	check(threat_back_uid >= 0 and selected_threat == threat_front_uid, "human target selection prioritizes a Goblin farther along the route and closer to the Gate")
	main.swarm.clear_swarm()
	main.swarm.running = true
	var uncredited_uid: int = main.swarm._append_unit(main.navigation.spawn_position, Units.GOBLIN)
	main.swarm.damage_goblin(uncredited_uid, 1.0, false, false)
	check(is_equal_approx(main.kingdom.favor, 0.0), "player-caused Goblin deaths do not grant Royal Favor")
	var credited_uid: int = main.swarm._append_unit(main.navigation.spawn_position + Vector2(12.0, 0.0), Units.TANK_ORC)
	main.swarm.damage_goblin(credited_uid, 18.0, false, true)
	check(is_equal_approx(main.kingdom.favor, 5.0), "Kingdom-attributed Tank Orc kills grant their configured Favor reward")
	main.human_army.start_raid(main.navigation.gate_position, main.defenses.barrack_spawn_points_world())
	check(main.human_army.running and main.human_army.count >= 4, "Kingdom deploys an initial Gate/Barracks army")
	var men_at_arms_index := -1
	for human_index in range(main.human_army.count):
		if main.human_army.unit_types[human_index] == HumanUnits.MEN_AT_ARMS:
			men_at_arms_index = human_index
			break
	if men_at_arms_index >= 0:
		main.human_army.facings[men_at_arms_index] = Vector2.RIGHT
		main.human_army._upload_instances(1.0)
		var human_base := men_at_arms_index * 12
		var human_scale: float = main.human_army.visual_scales[men_at_arms_index]
		check(is_equal_approx(main.human_army.instance_buffer[human_base + 1], -human_scale) and is_equal_approx(main.human_army.instance_buffer[human_base + 4], human_scale), "Men-at-Arms use the exact same facing transform basis as Goblins")
	main.defenses.start_raid(1.0)
	var outside_map_world: Vector2 = main.navigation.layout.to_global(Vector2(-120.0, -120.0))
	var sapper_probe_world: Vector2 = main.navigation.layout.to_global(main.navigation.spawn_position)
	check(not main.defenses.sapper_approach_still_valid(sapper_probe_world, outside_map_world), "Sapper approach validation rejects out-of-bounds target points")
	var prior_human_count: int = main.human_army.count
	var dispatched_men: int = main.human_army.dispatch_troops(HumanUnits.MEN_AT_ARMS, 1, main.navigation.gate_position)
	if dispatched_men > 0:
		var lobba_men_uid: int = main.human_army.uids[prior_human_count]
		var lobba_men_position: Vector2 = main.human_army.unit_position(lobba_men_uid)
		var lobba_men_index := int(main.human_army.uid_to_index[lobba_men_uid])
		var lobba_men_health := float(main.human_army.health[lobba_men_index])
		main.defenses.rock_impact(main.human_army.to_global(lobba_men_position), 20.0, 3.0, 0.0)
		var after_lobba_index: int = int(main.human_army.uid_to_index.get(lobba_men_uid, -1))
		check(after_lobba_index >= 0 and float(main.human_army.health[after_lobba_index]) < lobba_men_health, "Heavy Lobba area damage reaches Royal Favor Men-at-Arms")
	# Corpse sprites are capped and pooled; a very large death burst must not
	# create thousands of physics bodies or exceed the MultiMesh capacity.
	if main.corpses != null:
		main.corpses.call("clear_corpses")
		var corpse_points := PackedVector2Array()
		var corpse_origin: Vector2 = main.navigation.layout.to_global(main.navigation.spawn_position)
		for corpse_index in range(340):
			var corpse_angle := TAU * float(corpse_index) / 340.0
			corpse_points.append(corpse_origin + Vector2.RIGHT.rotated(corpse_angle) * 3.0)
		main.corpses.call("add_corpses", corpse_points)
		check(int(main.corpses.call("active_corpse_count")) == 320, "semi-ragdoll corpse pile is pooled and capped at 320 instances")
		main.corpses.call("clear_corpses")
	main.human_army._upload_instances(1.0)
	var human_render_base := 0
	check(is_equal_approx(main.human_army.instance_buffer[human_render_base + 3], main.human_army.positions[0].x) and is_equal_approx(main.human_army.instance_buffer[human_render_base + 7], main.human_army.positions[0].y), "human troop MultiMesh transform writes world position into the correct origin slots")
	var human_forward := Vector2(-main.human_army.instance_buffer[human_render_base + 4], -main.human_army.instance_buffer[human_render_base + 5]).normalized()
	check(human_forward.dot(main.human_army.facings[0].normalized()) > 0.98, "Men-at-Arms sprite forward axis matches their live movement facing")
	var reverse_direction: Vector2 = main.human_army._reverse_flow_at(main.navigation.gate_position)
	var toward_spawn: Vector2 = (main.navigation.spawn_position - main.navigation.gate_position).normalized()
	check(reverse_direction.dot(toward_spawn) > 0.25, "human flow field routes from the Gate toward the Goblin Spawn")
	var route_probe_start: Vector2 = main.human_army.positions[0]
	var route_probe := route_probe_start
	for probe_step in range(150):
		var route_dir: Vector2 = main.human_army._reverse_flow_at(route_probe)
		route_probe = main.human_army._move_with_avoidance(route_probe, route_dir, main.human_army.collision_radii[0], main.human_army.speeds[0] / 30.0)
	check(route_probe.distance_to(route_probe_start) > 120.0, "human route steering continues through corners instead of freezing at the first blocked step")
	var levy_position: Vector2 = main.human_army.positions[0]
	var enemy_uid: int = main.swarm._append_unit(main.swarm.to_local(levy_position + Vector2(12.0, 0.0)), Units.GOBLIN)
	main.human_army.attack_timers[0] = 0.0
	main.human_army._physics_process(1.0 / 30.0)
	check(not main.swarm.uid_to_index.has(enemy_uid) and is_equal_approx(main.kingdom.favor, 6.0), "human troops kill Goblins through the shared damage path and earn Favor")
	main.kingdom.award_kills({Units.GOBLIN: 40})
	var before_dispatch: int = main.human_army.active_count()
	var plan: Dictionary = main.kingdom.evaluate_dispatch(main.human_army.count_unit_type(HumanUnits.LEVY), main.human_army.count_unit_type(HumanUnits.MEN_AT_ARMS), before_dispatch, 10, 2.0)
	main._attempt_kingdom_dispatch(plan)
	check(main.human_army.active_count() == before_dispatch + 3, "Kingdom buys and spawns a Levy reinforcement batch after earning enough Favor")
	check(is_equal_approx(main.kingdom.favor_spent, 20.0) and is_equal_approx(main.kingdom.favor, 26.0), "successful reinforcement dispatch spends the configured Royal Favor")
	main.kingdom.award_kills({Units.GOBLIN: 20})
	var after_levies: int = main.human_army.active_count()
	var elite_plan: Dictionary = main.kingdom.evaluate_dispatch(main.human_army.count_unit_type(HumanUnits.LEVY), main.human_army.count_unit_type(HumanUnits.MEN_AT_ARMS), after_levies, 10, 1.1)
	main._attempt_kingdom_dispatch(elite_plan)
	check(main.human_army.active_count() == after_levies + 2, "Kingdom also dispatches a Men-at-Arms batch when its Favor and composition allow it")
	check(is_equal_approx(main.kingdom.favor_spent, 56.0) and is_equal_approx(main.kingdom.favor, 10.0), "Men-at-Arms dispatch spends the higher Favor cost")
	var human_target_uid: int = main.human_army.uids[0]
	var human_target_position: Vector2 = main.human_army.unit_position(human_target_uid)
	var human_target_index: int = int(main.human_army.uid_to_index.get(human_target_uid, -1))
	var human_hp_before: float = main.human_army.health[human_target_index]
	main.swarm.target = main.swarm.spawned
	main.swarm._append_unit(main.swarm.to_local(human_target_position + Vector2(12.0, 0.0)), Units.GOBLIN)
	main.swarm._physics_process(1.0 / 30.0)
	check(main.human_army.health[human_target_index] < human_hp_before, "Goblin units retaliate against nearby human troops")
	var fallen_troop_uid: int = main.human_army.uids[1]
	var stains_before: int = main.blood.count
	main.human_army.damage_uid(fallen_troop_uid, main.human_army.health[1])
	check(main.human_army.unit_position(fallen_troop_uid) == Vector2.INF and main.blood.count == stains_before + 1, "human troops can die and leave battlefield feedback")
	main.human_army._physics_process(1.0 / 30.0)
	check(not main.human_army.uid_to_index.has(fallen_troop_uid), "dead human troops are compacted out of the simulation")
	main.human_army.stop_raid()
	main.kingdom.finish_raid()
	main.queue_free()
	await process_frame

func _test_debug_cheats() -> void:
	print("Progression: debug resource and unlock cheats")
	var p: ProgressScript = ProgressScript.new()
	p.save_path = "user://test_debug_cheats.cfg"
	p.enabled = true
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p.save_path))
	p.load_state(true)
	p.bank = 37
	p.trophies = 1
	p.reserve = 85
	p.save_state()
	p.set_debug_infinite_resources(true)
	check(p.debug_infinite_resources and p.bank == ProgressScript.DEBUG_RESOURCE_BALANCE and p.trophies == ProgressScript.DEBUG_RESOURCE_BALANCE and p.reserve == ProgressScript.MAX_RESERVE, "infinite resources supplies Scrap, Trophies and maximum Reserve")
	check(p.can_buy_node("tank_orc") and p.buy_node("tank_orc") and p.trophies == ProgressScript.DEBUG_RESOURCE_BALANCE, "Trophy unlocks can be purchased for free during the debug cheat")
	p.unlock_everything()
	var all_nodes_maxed := true
	for id in ProgressScript.NODES:
		if p.node_rank(str(id)) != int(ProgressScript.NODES[id].max):
			all_nodes_maxed = false
	check(all_nodes_maxed and p.unlocked_level == ProgressScript.MAPS.size() - 1, "unlock everything maxes the tree and opens every campaign map")
	check(p.has("tank_orc") and p.has("sapper") and p.ability_unlocked("call_horde"), "unlock everything enables both specialists and every ability")
	var loaded: ProgressScript = ProgressScript.new()
	loaded.save_path = p.save_path
	loaded.load_state(true)
	check(loaded.bank == 37 and loaded.trophies == 1 and loaded.reserve == 85, "debug resource balances are not written into the player's save")
	check(loaded.has("tank_orc") and loaded.has("sapper") and loaded.unlocked_level == ProgressScript.MAPS.size() - 1, "debug unlocks persist across a restart")
	p.set_debug_infinite_resources(false)
	check(not p.debug_infinite_resources and p.bank == 37 and p.trophies == 1 and p.reserve == 85, "turning infinite resources off restores the pre-cheat balances")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p.save_path))


func _test_kingdom_economy() -> void:
	print("Kingdom: kill-earned Royal Favor, spending, affordability and cooldowns")
	var director = KingdomDirectorScript.new()
	root.add_child(director)
	check(not director.raid_active and director.favor == 0.0, "Kingdom economy starts idle with no carried-over Favor")
	director.start_raid()
	director._process(20.0)
	check(is_equal_approx(director.favor, 0.0), "Royal Favor does not accrue passively over time")
	var earned := director.award_kills({Units.GOBLIN: 2, Units.TANK_ORC: 1, Units.SAPPER: 1})
	check(is_equal_approx(earned, 9.0) and is_equal_approx(director.favor, 9.0), "Goblin, Tank Orc and Sapper kills award weighted Favor")
	check(director.can_afford(9.0) and not director.can_afford(10.0), "affordability reflects kill-earned Favor")
	director.award_kills({Units.GOBLIN: 200})
	check(is_equal_approx(director.favor, director.max_favor), "Royal Favor clamps at its storage cap")
	check(director.favor_overflow > 0.0, "excess Favor is tracked rather than exceeding the cap")
	check(director.try_use_action("dispatch_levies"), "an affordable Kingdom action spends Favor")
	check(is_equal_approx(director.favor_spent, 20.0), "spending updates raid statistics")
	check(director.cooldown_remaining("dispatch_levies") > 0.0 and not director.try_use_action("dispatch_levies"), "action cooldown prevents immediate repeat spending")
	check(not director.try_use_action("unknown_action"), "unknown action IDs are rejected")
	director._process(8.0)
	check(is_equal_approx(director.cooldown_remaining("dispatch_levies"), 0.0), "action cooldown expires with raid time")
	var summary: Dictionary = director.finish_raid()
	check(is_equal_approx(float(summary.get("generated", -1.0)), 209.0) and is_equal_approx(float(summary.get("overflow", -1.0)), 109.0) and is_equal_approx(float(summary.get("spent", -1.0)), 20.0), "raid summary reports total Favor earned, overflow, and spending")
	check(not director.raid_active and not director.try_use_action("dispatch_levies"), "Kingdom actions are disabled after the raid ends")
	director.queue_free()

func _test_save_roundtrip() -> void:
	print("Progression: save and load")
	var p: ProgressScript = ProgressScript.new()
	p.save_path = "user://test_progress.cfg"
	p.enabled = true
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p.save_path))
	p.load_state(true)
	p.bank = 500
	p.buy_node("muster")
	p.buy_node("packed_camps")
	p.buy_node("packed_camps")
	p.buy_node("scavengers")
	p.reserve = 100
	p.select_level(0)
	p.trophies = 5
	p._set_rank("rock_lobber", 1)
	p._set_rank("tank_orc", 1)
	p.set_tank_orc_cap(3)
	p._set_rank("sapper", 1)
	p.set_sapper_cap(2)
	p.set_loadout_slot(1, "rock_lobber")
	p.bank = 77
	p.save_state()
	var loaded: ProgressScript = ProgressScript.new()
	loaded.save_path = "user://test_progress.cfg"
	loaded.load_state(true)
	check(loaded.node_rank("packed_camps") == 2, "ranks survive a save and load")
	check(loaded.has("muster") and loaded.has("scavengers"), "owned nodes survive a save and load")
	check(loaded.has("rock_lobber") and loaded.has("tank_orc"), "Trophy unlocks survive a save and load")
	check(loaded.tank_orc_cap == 3, "Tank Orc roster cap survives a save and load")
	check(loaded.has("sapper") and loaded.sapper_cap == 2, "Sapper unlock and roster cap survive a save and load")
	check(loaded.bank == 77 and loaded.reserve == 100, "Scrap and Reserve points survive a save and load")
	check(loaded.trophies == 5, "Trophies survive a save and load")
	check(loaded.loadout[1] == "rock_lobber", "loadout survives a save and load")
	check(is_equal_approx(loaded.reward_multiplier(), 1.25) and loaded.recruit_amount() == 9, "effects return after load")
	# Slice 2.4-era saves could record the Trophy unlock but leave the preferred
	# specialist cap at zero, which made the unit appear impossible to hire.
	var sapper_legacy := ConfigFile.new()
	sapper_legacy.set_value("meta", "version", 11)
	sapper_legacy.set_value("raid", "reserve", 100)
	sapper_legacy.set_value("campaign", "ranks", {"sapper": 1, "goblin_archer": 1})
	sapper_legacy.set_value("warband", "sapper_cap", 0)
	sapper_legacy.set_value("warband", "goblin_archer_cap", 0)
	sapper_legacy.save(p.save_path)
	var sapper_migrated: ProgressScript = ProgressScript.new()
	sapper_migrated.save_path = "user://test_progress.cfg"
	sapper_migrated.load_state(true)
	check(sapper_migrated.has("sapper") and sapper_migrated.sapper_cap == 1, "v11 Sapper unlock migrates to one hireable slot")
	check(sapper_migrated.has("goblin_archer") and sapper_migrated.goblin_archer_cap == 1, "v11 Goblin Archer unlock migrates to one hireable slot")
	# Older saves migrate: keep Scrap/reserve, drop nodes that no longer exist
	# and earn retroactive Trophies for maps they had already unlocked.
	var legacy := ConfigFile.new()
	legacy.set_value("raid", "scrap", 500)
	legacy.set_value("raid", "reserve", 200)
	legacy.set_value("campaign", "level", 1)
	legacy.set_value("campaign", "unlocked", 2)
	legacy.set_value("campaign", "ranks", {"quick_feet": 1})
	legacy.save(p.save_path)
	var migrated: ProgressScript = ProgressScript.new()
	migrated.save_path = "user://test_progress.cfg"
	migrated.load_state(true)
	check(migrated.bank == 500 and migrated.reserve == 200, "old saves keep Scrap and reserve")
	check(not migrated.has("quick_feet") and migrated.ranks.is_empty(), "old base-goblin stat nodes are dropped in the reworked tree")
	check(migrated.unlocked_level == 2 and migrated.is_cleared(0) and migrated.is_cleared(1), "old progress marks earlier maps cleared")
	check(migrated.trophies == 2, "old clears grant retroactive Trophies")
	check(migrated.loadout[0] == "rally_banner" and migrated.loadout[1] == "" and migrated.loadout[2] == "", "old saves get the default Banner loadout")
	# Current saves sanitize a tampered loadout: locked verbs and duplicates
	# drop, and an all-empty loadout falls back to the free Banner.
	p.save_state()
	var patched := ConfigFile.new()
	patched.load(p.save_path)
	patched.set_value("campaign", "loadout", ["warboss", "rock_lobber", "rock_lobber"])
	patched.save(p.save_path)
	var sanitized: ProgressScript = ProgressScript.new()
	sanitized.save_path = "user://test_progress.cfg"
	sanitized.load_state(true)
	check(sanitized.loadout[0] == "" and sanitized.loadout[1] == "rock_lobber" and sanitized.loadout[2] == "", "loading drops locked and duplicate loadout verbs")
	patched.set_value("campaign", "loadout", ["", "", ""])
	patched.save(p.save_path)
	var refilled: ProgressScript = ProgressScript.new()
	refilled.save_path = "user://test_progress.cfg"
	refilled.load_state(true)
	check(refilled.loadout[0] == "rally_banner", "an empty saved loadout falls back to Rally Banner")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p.save_path))

func _test_sapper_roster_across_maps() -> void:
	print("Progression: Sapper roster remains global across campaign maps")
	var path := "user://test_sapper_maps.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var progress: ProgressScript = ProgressScript.new()
	progress.save_path = path
	progress.load_state(true)
	progress.reserve = 120
	progress.unlocked_level = ProgressScript.MAPS.size() - 1
	progress._set_rank("tank_orc", 1)
	progress._set_rank("sapper", 1)
	progress._set_rank("goblin_archer", 1)
	progress.set_tank_orc_cap(2)
	progress.set_sapper_cap(3)
	progress.set_goblin_archer_cap(2)
	progress.set_deploy_budget(100)
	progress.save_state()
	# Preferred Sapper caps remain editable even when Tank Orc allocation
	# temporarily consumes the selected Reserve budget.
	progress.set_tank_orc_cap(ProgressScript.MAX_TANK_ORC_CAP)
	progress.set_deploy_budget(20)
	check(progress.selected_sapper_count() == 0 and progress.set_sapper_cap(4) and progress.sapper_cap == 4, "Sapper roster preference can be changed while the current budget is fully committed to Tank Orcs")
	progress.set_tank_orc_cap(2)
	progress.set_deploy_budget(100)
	progress.reserve = 300
	progress.set_deploy_budget(300)
	# F6 used to snapshot/restore Warband caps along with resources, causing F7
	# unlocks and manual composition edits to revert after a map reload.
	progress.set_debug_infinite_resources(true)
	check(progress.tank_orc_cap == 2 and progress.sapper_cap == 4 and progress.goblin_archer_cap == 2, "F6 infinite resources does not alter preferred Warband composition")
	check(progress.selected_budget() == 300, "F6 Reserve fill does not silently enlarge the selected raid budget")
	progress.set_deploy_budget(240)
	check(progress.selected_budget() == 240, "Raid budget remains editable while F6 infinite resources is active")
	progress.set_deploy_budget(300)
	progress.unlock_everything()
	progress.set_goblin_archer_cap(7)
	progress.set_sapper_cap(5)
	progress.set_tank_orc_cap(4)
	progress.save_state()
	for map_index in range(ProgressScript.MAPS.size()):
		progress.select_level(map_index)
		var reloaded: ProgressScript = ProgressScript.new()
		reloaded.save_path = path
		reloaded.load_state(true)
		check(reloaded.level == map_index and reloaded.has("sapper") and reloaded.sapper_cap == 5 and reloaded.has("goblin_archer") and reloaded.goblin_archer_cap == 7 and reloaded.tank_orc_cap == 4, "Specialist unlocks and roster selections survive travel/reload on map %d" % (map_index + 1))
		reloaded.set_debug_infinite_resources(true)
		progress = reloaded
	check(progress.selected_sapper_count() == 5 and progress.selected_goblin_archer_count() == 7, "Sapper and Archer selectors remain available after cycling campaign maps")
	progress.set_goblin_archer_cap(6)
	check(progress.set_goblin_archer_cap(7) and progress.goblin_archer_cap == 7, "Goblin Archer preferred cap can be decreased and increased again")
	progress.set_debug_infinite_resources(false)
	check(progress.tank_orc_cap == 4 and progress.sapper_cap == 5 and progress.goblin_archer_cap == 7, "Turning off infinite resources does not roll back Warband composition")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _test_terrain_geometry_foundation() -> void:
	print("TerrainGeometry: smooth contours and radius-aware clearance")
	var region = TerrainRegionScript.new()
	region.control_points = PackedVector2Array([
		Vector2(20, 20), Vector2(150, 20), Vector2(150, 48),
		Vector2(68, 48), Vector2(68, 150), Vector2(20, 150)
	])
	check(region.polygon.size() > region.control_points.size(), "terrain region keeps its original baked rounded contour")
	check(not Geometry2D.triangulate_polygon(region.polygon).is_empty(), "terrain region visual polygon remains triangulatable")
	region.free()
	var rectangle := PackedVector2Array([
		Vector2(20, 20), Vector2(180, 20), Vector2(180, 100), Vector2(20, 100)
	])
	var geometry := TerrainGeometry.new()
	geometry.build([{"points": rectangle, "cost": 1}], [], Vector2i(200, 120), true)
	check(geometry.has_boundaries and geometry.boundary_segments.size() == 4, "simple battlefield contour produces four exact collision edges")
	check(geometry.safe(Vector2(80, 60), 7.0), "road interior clears a standard troop radius")
	check(not geometry.safe(Vector2(40, 26), 7.0), "exact collision check rejects positions too close to an edge")
	var nav = NavigationFieldScript.new()
	nav.geometry = geometry
	nav.blocker_items = []
	check(nav.safe_fast(Vector2(80, 60), 7.0), "precomputed clearance mask accepts safe standard-radius positions")
	var fast_near_edge := nav.safe_fast(Vector2(40, 26), 5.0)
	check(not fast_near_edge or geometry.safe(Vector2(40, 26), 5.0), "fast clearance never reports a false-safe position")
	check(not nav.safe_fast(Vector2(40, 26), 10.0), "larger units use exact clearance instead of the small-unit mask")
	for segment in geometry.boundary_segments:
		check(segment.size() == 2 and segment[0].distance_squared_to(segment[1]) > 0.0001, "collision contour contains no zero-length edges")
	var overlap_a := PackedVector2Array([Vector2(20, 20), Vector2(110, 20), Vector2(110, 100), Vector2(20, 100)])
	var overlap_b := PackedVector2Array([Vector2(90, 20), Vector2(180, 20), Vector2(180, 100), Vector2(90, 100)])
	var joined_geometry := TerrainGeometry.new()
	joined_geometry.build([{"points": overlap_a, "cost": 1}, {"points": overlap_b, "cost": 1}], [], Vector2i(200, 120), true)
	check(joined_geometry.safe(Vector2(100, 60), 12.0), "overlapping battlefield regions do not create hidden internal collision edges")

func _test_flow_field() -> void:
	print("FlowField: maps build and reach the gate")
	for path in ["res://maps/Outpost.tscn", "res://maps/BriarPass.tscn", "res://maps/Citadel.tscn"]:
		var map: Node2D = (load(path) as PackedScene).instantiate()
		root.add_child(map)
		await process_frame
		var layout = map
		var terrain: Array = layout.regions("Terrain")
		check(map.get_node_or_null("Terrain") != null, "%s uses the new Terrain region group" % path)
		check(map.get_node_or_null("Terrain/Battlefield") != null and terrain.size() == 3, "%s uses one authored battlefield plus two terrain overlays" % path)
		check(map.get_node_or_null("EnvironmentArt") != null, "%s has authored gate-quarter and map identity art" % path)
		var geometry := TerrainGeometry.new()
		geometry.build(terrain, layout.regions("Walls"), layout.map_size, true)
		check(geometry.has_boundaries and not geometry.boundary_segments.is_empty(), "%s builds collision contours from the same terrain polygons as the renderer" % path)
		var posts := map.get_node_or_null("DefensePosts")
		if posts != null:
			for post in posts.get_children():
				var post_marker := post as Node2D
				if post_marker != null:
					check(geometry.safe(post_marker.position, 7.0), "%s defense post %s has battlefield clearance" % [path, post.name])
		var map_theme_id: int = int(map.get("map_theme"))
		var battlefield := map.get_node("Terrain/Battlefield") as Polygon2D
		var expected_surface := Color("#789b59") if map_theme_id == MapLayoutScript.MapTheme.OUTPOST else (Color("#55794c") if map_theme_id == MapLayoutScript.MapTheme.BRIAR_PASS else Color("#85866a"))
		check(battlefield.color.is_equal_approx(expected_surface), "%s has a visible map-specific battlefield surface tint" % path)
		var rough_sample := Vector2(940, 420) if map_theme_id == MapLayoutScript.MapTheme.OUTPOST else (Vector2(1040, 680) if map_theme_id == MapLayoutScript.MapTheme.BRIAR_PASS else Vector2(1000, 960))
		var wall_regions: Array = layout.regions("Walls")
		var expected_wall_count := 24 if map_theme_id == MapLayoutScript.MapTheme.OUTPOST else (26 if map_theme_id == MapLayoutScript.MapTheme.BRIAR_PASS else 29)
		check(wall_regions.size() >= expected_wall_count, "%s has a dense tower-defense wall network with multiple chokepoints" % path)
		if map_theme_id == MapLayoutScript.MapTheme.BRIAR_PASS:
			check(map.get_node_or_null("Walls/HeartwoodCurtain_1") != null and map.get_node_or_null("Walls/WestRootHook") != null and map.get_node_or_null("Walls/FallenPineNorth") != null, "%s has slanted thorn curtains, root hooks and organic islands" % path)
		elif map_theme_id == MapLayoutScript.MapTheme.CITADEL:
			check(map.get_node_or_null("Walls/WestCurtain_1") != null and map.get_node_or_null("Walls/GatehouseCurtain_1") != null and map.get_node_or_null("Walls/NorthwestBarracksYard") != null, "%s has layered fortress curtains and defensible barracks yards" % path)
		else:
			check(map.get_node_or_null("Walls/WestSluice_1") != null and map.get_node_or_null("Walls/OldWellEnclosure") != null and map.get_node_or_null("Walls/MarketHallNorth") != null, "%s has a ruined settlement maze with tower pockets" % path)
		check(geometry.cost_at(rough_sample) == 2 and geometry.safe(rough_sample, 7.0), "%s rough-ground overlay adds cost without blocking movement" % path)
		check(map.get_node_or_null("Terrain/MainRoad") == null and map.get_node_or_null("Terrain/Detour1") == null, "%s has no legacy road/detour regions" % path)
		check(geometry.safe(layout.gate_position() + Vector2(55.0, 0.0), 7.0), "%s has traversable courtyard space beyond the Gate" % path)
		check(geometry.safe(layout.block_center(), 7.0), "%s temporary blocker marker sits in a valid lane pocket" % path)
		var reverse_field: Dictionary = FlowField.build(
			layout, false, geometry, layout.spawn_position(), true,
			Vector2.INF, PackedInt32Array(), [], 0.0, HumanUnits.MAX_COLLISION_RADIUS
		)
		var reverse_walk: PackedByteArray = reverse_field.walk
		var reverse_size: Vector2i = reverse_field.size
		var reverse_spawn_x := clampi(int(layout.spawn_position().x / FlowField.CELL), 0, reverse_size.x - 1)
		var reverse_spawn_y := clampi(int(layout.spawn_position().y / FlowField.CELL), 0, reverse_size.y - 1)
		var reverse_spawn_index := reverse_spawn_y * reverse_size.x + reverse_spawn_x
		check(reverse_walk[reverse_spawn_index] == 1, "%s reverse field keeps a clearance-safe destination for human troops" % path)
		var gate_approach: Vector2 = layout.gate_position() - Vector2(52.0, 0.0)
		var reverse_gate_x := clampi(int(gate_approach.x / FlowField.CELL), 0, reverse_size.x - 1)
		var reverse_gate_y := clampi(int(gate_approach.y / FlowField.CELL), 0, reverse_size.y - 1)
		var reverse_gate_index := reverse_gate_y * reverse_size.x + reverse_gate_x
		check(reverse_walk[reverse_gate_index] == 1, "%s reverse field connects the Gate approach to the Goblin Spawn with unit clearance" % path)
		if posts != null:
			for post in posts.get_children():
				var post_marker := post as Node2D
				if post_marker != null:
					var post_x := clampi(int(post_marker.position.x / FlowField.CELL), 0, reverse_size.x - 1)
					var post_y := clampi(int(post_marker.position.y / FlowField.CELL), 0, reverse_size.y - 1)
					check(reverse_walk[post_y * reverse_size.x + post_x] == 1, "%s can route between Spawn and defense pocket %s" % [path, post.name])
		var max_unit_radius := Units.max_collision_radius()
		var field: Dictionary = FlowField.build(layout, false, geometry, Vector2.INF, true, Vector2.INF, PackedInt32Array(), [], 0.0, max_unit_radius)
		var size: Vector2i = field.size
		var walk: PackedByteArray = field.walk
		var dirs: PackedVector2Array = field.dirs
		var spawn: Vector2 = layout.spawn_position()
		var sx := clampi(int(spawn.x / FlowField.CELL), 0, size.x - 1)
		var sy := clampi(int(spawn.y / FlowField.CELL), 0, size.y - 1)
		var spawn_index := sy * size.x + sx
		check(walk[spawn_index] == 1 and dirs[spawn_index].length() > 0.9, "%s has a flow at the spawn" % path)
		# A rally field is a full flow field toward an off-path banner point.
		var goal: Vector2 = spawn + Vector2(80, 40)
		var rally: Dictionary = FlowField.build(layout, false, geometry, goal, true, Vector2.INF, PackedInt32Array(), [], 0.0, max_unit_radius)
		var rally_dirs: PackedVector2Array = rally.dirs
		check(rally_dirs.size() == dirs.size() and rally_dirs[spawn_index].length() > 0.9, "%s builds a rally flow field toward a point" % path)
		var blocked: Dictionary = FlowField.build(layout, true, geometry, Vector2.INF, true, Vector2.INF, PackedInt32Array(), [], 0.0, max_unit_radius)
		var blocked_walk: PackedByteArray = blocked.walk
		check(blocked_walk.size() == walk.size(), "%s blocked field has the same size" % path)
		root.remove_child(map)
		map.free()

func _test_warden_aim() -> void:
	print("Swarm: warden swing picks the fullest arc")
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	main.save_progress = false
	main.start_level = 0
	root.add_child(main)
	await process_frame
	await process_frame
	var swarm = main.swarm
	swarm.clear_swarm()
	swarm.running = true
	var center := Vector2(500, 500)
	for i in range(10):
		swarm.positions[i] = center + Vector2.LEFT.rotated(float(i) * 0.04) * 20.0
	for i in range(3):
		swarm.positions[10 + i] = center + Vector2.RIGHT.rotated(float(i) * 0.04) * 20.0
	swarm.count = 13
	var aim: Vector2 = swarm.best_arc_direction(center, 44.0, 1.35, Vector2.RIGHT)
	check(aim != Vector2.INF and _cone_hits(swarm, center, aim, 44.0, 1.35) == 10, "swings at the arc holding the most goblins, even when facing away")
	check(aim.dot(Vector2.LEFT) > 0.0, "does not swing at the smaller cluster")
	swarm.count = 0
	for side in [Vector2.LEFT, Vector2.RIGHT]:
		for i in range(5):
			swarm.positions[swarm.count] = center + side.rotated(float(i) * 0.04) * 20.0
			swarm.count += 1
	var tie: Vector2 = swarm.best_arc_direction(center, 44.0, 1.35, Vector2.RIGHT)
	check(tie.distance_to(Vector2.RIGHT) < 0.01, "equal clusters keep the current facing")
	swarm.count = 0
	for i in range(7):
		swarm.positions[i] = center + Vector2.LEFT.rotated(float(i) * 0.04) * 20.0
		swarm.aggro_weights[i] = 1.0
		swarm.uids[i] = 700 + i
	var tank_index := 7
	var tank_uid := 900
	swarm.positions[tank_index] = center + Vector2.RIGHT * 30.0
	swarm.aggro_weights[tank_index] = float(Units.get_definition(Units.TANK_ORC).aggro_weight)
	swarm.uids[tank_index] = tank_uid
	swarm.count = 8
	var weighted_aim: Vector2 = swarm.best_arc_direction(center, 44.0, 1.35, Vector2.LEFT)
	check(weighted_aim.dot(Vector2.RIGHT) > 0.8, "Warden aims toward a Tank Orc over a larger nearby Goblin cluster")
	check(swarm.nearest_uid_in_radius(center, 44.0) == tank_uid, "Archer target query prioritizes a Tank Orc over a closer Goblin")
	var knight_target: Vector2 = swarm.most_attractive_in_radius(center, 44.0)
	check(knight_target.distance_to(swarm.positions[tank_index]) < 0.01, "Knight pursuit query also prioritizes a Tank Orc over a closer Goblin")
	for i in range(3):
		swarm.positions[i] = center + Vector2.RIGHT.rotated(-0.08 + float(i) * 0.08) * 18.0
		swarm.health[i] = 5.0
		swarm.max_health[i] = 5.0
	swarm.positions[tank_index] = center + Vector2.RIGHT * 30.0
	swarm.health[tank_index] = 18.0
	swarm.max_health[tank_index] = 18.0
	swarm.damage_arc(center, Vector2.RIGHT, 44.0, 0.8, 1.0, 1)
	check(is_equal_approx(swarm.health[tank_index], 17.0) and is_equal_approx(swarm.health[0], 5.0), "Knight's limited melee target selection spends its hit on the attractive Tank Orc")
	swarm.count = 0
	check(swarm.best_arc_direction(center, 44.0, 1.35, Vector2.RIGHT) == Vector2.INF, "no unit in reach returns no Warden direction")
	swarm.start_raid(4, 1.0, 0, 0, {Units.TANK_ORC: 2})
	check(swarm.count == 2 and swarm.spawned == 2 and swarm.unit_types[0] == Units.TANK_ORC and swarm.unit_types[1] == Units.TANK_ORC, "mixed raid composition pre-spawns the selected Tank Orcs")
	var tank_spawn_uid: int = swarm.uids[0]
	check(swarm.damage_goblin(tank_spawn_uid, 2.0, true) and swarm.uid_to_index.has(tank_spawn_uid), "Archer one-shot flag deals damage but does not instantly kill an armored Tank Orc")
	var tank_spawn_pos: Vector2 = swarm.goblin_position(tank_spawn_uid)
	swarm.damage_arc(tank_spawn_pos - Vector2(8, 0), Vector2.RIGHT, 20.0, PI, 2.0, -1, true)
	check(swarm.uid_to_index.has(tank_spawn_uid), "Warden one-shot flag also respects Tank Orc armor")
	for frame in range(5):
		await physics_frame
	var spawned_tanks := 0
	for i in range(swarm.count):
		if swarm.unit_types[i] == Units.TANK_ORC:
			spawned_tanks += 1
	check(swarm.spawned == 4 and spawned_tanks == 2, "regular Goblins fill the remaining deployment slots")
	swarm.stop_raid()
	swarm.running = false
	main.queue_free()
	await process_frame

func _test_swarm_hash_removal() -> void:
	print("Swarm: spatial hash remains consistent after goblin removal and compaction")
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	main.save_progress = false
	main.start_level = 0
	root.add_child(main)
	await process_frame
	await process_frame
	var swarm = main.swarm
	swarm.clear_swarm()
	swarm.running = true
	var float_uid: int = swarm._append_unit(swarm.navigation.spawn_position, Units.GOBLIN)
	var float_index: int = int(swarm.uid_to_index.get(float_uid, -1))
	check(float_uid > 0 and float_index == 0 and swarm.unit_types[float_index] == Units.GOBLIN, "registered units spawn with a cached unit type")
	check(is_equal_approx(swarm.health[float_index], 1.0) and is_equal_approx(swarm.max_health[float_index], 1.0), "unit health is stored in float arrays")
	check(swarm.damage_goblin(float_uid, 0.25) and is_equal_approx(swarm.health[float_index], 0.75), "fractional damage leaves fractional goblin health")
	check(swarm.damage_goblin(float_uid, 0.75) and swarm.last_deaths == 1, "fractional damage removes a unit at zero health")
	check(swarm.spawn_unit(999, swarm.navigation.spawn_position) == -1, "spawning an unknown unit definition is rejected")
	swarm.running = false
	swarm.clear_swarm()
	swarm.count = 130 # Exercise the spatial-hash query path (> 128 units).
	swarm.uid_to_index.clear()
	swarm.hash_heads.fill(-1)
	var cluster_center: Vector2 = swarm.navigation.spawn_position
	for i in range(swarm.count):
		var pos := cluster_center + Vector2(float(i % 13) * 2.0 - 12.0, float(i / 13) * 2.0 - 9.0)
		swarm.positions[i] = pos
		swarm.collision_radii[i] = swarm.ball_radius
		swarm.aggro_weights[i] = 1.0
		swarm.uids[i] = 1000 + i
		swarm.uid_to_index[1000 + i] = i
		swarm._hash_insert(i, pos)
	var moved_uid: int = swarm.uids[129]
	var moved_pos: Vector2 = swarm.positions[129]
	swarm._remove_at(3)
	check(swarm.count == 129 and swarm.uids[3] == moved_uid, "removing a middle slot compacts the last goblin into it")
	check(int(swarm.uid_to_index.get(moved_uid, -1)) == 3 and not swarm.uid_to_index.has(1003), "UID lookup follows the compacted goblin")
	check(_swarm_hash_is_consistent(swarm), "hash chains contain each live index exactly once after compaction")
	check(swarm.nearest_uid_in_radius(moved_pos, 1.0) == moved_uid, "hash-based nearest query finds the goblin moved into the removed slot")
	check(swarm.count_in_radius(cluster_center, 40.0) == 129, "hash-based radius count sees every remaining goblin")
	swarm._solve_crowd()
	check(_swarm_hash_is_consistent(swarm), "hash buckets are refreshed after crowd separation moves goblins")
	var removed_last_pos: Vector2 = swarm.positions[swarm.count - 1]
	swarm._remove_at(swarm.count - 1)
	check(swarm.count == 128 and _swarm_hash_is_consistent(swarm), "removing the last slot leaves no stale hash link")
	check(swarm.nearest_uid_in_radius(removed_last_pos, 0.5) == -1, "removed last goblin is absent from spatial queries")
	main.queue_free()
	await process_frame

func _swarm_hash_is_consistent(swarm) -> bool:
	var seen: Dictionary = {}
	for bucket in range(swarm.hash_heads.size()):
		var index: int = swarm.hash_heads[bucket]
		while index >= 0:
			if index >= swarm.count or seen.has(index) or int(swarm.cell_of[index]) != bucket:
				return false
			var expected_x := clampi(floori(swarm.positions[index].x / 11.0), 0, swarm.hash_cols - 1)
			var expected_y := clampi(floori(swarm.positions[index].y / 11.0), 0, swarm.hash_rows - 1)
			if expected_y * swarm.hash_cols + expected_x != bucket:
				return false
			seen[index] = true
			index = swarm.hash_next[index]
	return seen.size() == swarm.count

func _test_sapper_detonation() -> void:
	print("Swarm: Sapper manual/death detonation, chain reactions and friendly fire")
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	main.save_progress = false
	main.start_level = 0
	root.add_child(main)
	await process_frame
	await process_frame
	var swarm = main.swarm
	swarm.start_raid(20, 1.0, 0, 0, {Units.GOBLIN: 18, Units.SAPPER: 2})
	check(swarm.sapper_count == 0 and swarm.pending_sapper_spawns == 2 and swarm.goblin_spawn_target == 18, "Sappers are queued behind the opening Goblin wave instead of pre-spawned at the front")
	check(not swarm._should_spawn_sapper_now(), "Sappers wait until the opening Goblin screen is deployed")
	swarm.goblin_spawned_count = 12
	check(swarm._should_spawn_sapper_now(), "the first Sapper joins after a quarter of the regular wave has spawned")
	swarm.sappers_spawned_count = 1
	swarm.goblin_spawned_count = 15
	check(swarm._should_spawn_sapper_now(), "additional Sappers are staggered deeper into the Goblin wave")
	swarm.clear_swarm()
	swarm.start_raid(4, 1.0, 0, 0, {Units.SAPPER: 4})
	check(swarm.pending_sapper_spawns == 4 and swarm.goblin_spawn_target == 0 and SwarmScript.SAPPER_SPAWN_INTERVAL >= 0.4, "an all-Sapper roster still enters one unit at a time with a spawn interval")
	swarm.clear_swarm()
	swarm.running = true
	var center: Vector2 = main.navigation.spawn_position + Vector2(80.0, 0.0)
	var sapper_uid: int = swarm._append_unit(center, Units.SAPPER)
	var goblin_uid: int = swarm._append_unit(center + Vector2(12.0, 0.0), Units.GOBLIN)
	check(sapper_uid > 0 and goblin_uid > 0 and swarm.sapper_count == 1, "Sapper spawns through the shared unit simulation")
	check(swarm.detonate_sappers() == 1 and not swarm.uid_to_index.has(sapper_uid), "manual command detonates and removes the Sapper")
	check(not swarm.uid_to_index.has(goblin_uid) and swarm.sapper_count == 0, "Sapper blast damages friendly Goblins and clears its roster count")
	swarm.clear_swarm()
	swarm.running = true
	var death_center: Vector2 = main.navigation.spawn_position + Vector2(110.0, 0.0)
	var dying_sapper_uid: int = swarm._append_unit(death_center, Units.SAPPER)
	var nearby_sapper_uid: int = swarm._append_unit(death_center + Vector2(14.0, 0.0), Units.SAPPER)
	var nearby_goblin_uid: int = swarm._append_unit(death_center + Vector2(24.0, 0.0), Units.GOBLIN)
	check(swarm.damage_goblin(dying_sapper_uid, 4.0), "lethal damage can kill a Sapper")
	swarm.process_pending_sapper_explosions()
	check(swarm.uid_to_index.has(nearby_sapper_uid) and not swarm.uid_to_index.has(nearby_goblin_uid), "Sapper blast damages nearby Goblins without wiping fellow Sappers")
	check(swarm.sapper_count == 1 and swarm.pending_sapper_explosions.is_empty(), "single Sapper death creates one controlled blast, not a chain wipe")
	swarm.clear_swarm()
	swarm.running = true
	swarm.target = 1
	swarm.spawned = 1
	var banner_point: Vector2 = main.navigation.spawn_position
	var banner_sapper_uid: int = swarm._append_unit(banner_point, Units.SAPPER)
	swarm.place_banner(banner_point, 2.0)
	swarm._physics_process(1.0 / 30.0)
	var banner_sapper_index := int(swarm.uid_to_index.get(banner_sapper_uid, -1))
	check(banner_sapper_index >= 0 and swarm.rally_state[banner_sapper_index] == 0, "Sappers ignore a Rally Banner even when spawned directly on it")
	swarm.stop_raid()
	main.queue_free()
	await process_frame

func _test_raid_hud() -> void:
	print("HUD: compact ready bar, pre-raid loadout slots, Banner and trophies")
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	main.save_progress = false
	main.start_level = 0
	root.add_child(main)
	await process_frame
	await process_frame
	var hud = main.hud
	check(hud.top_bar.visible, "campaign bar shows while ready")
	check(hud.bar_title.text.contains("MUDDY TURNIP OUTPOST") and not hud.bar_title.clip_text, "the ready bar shows the full map name without clipping")
	var unleash_rect: Rect2 = hud.unleash.get_global_rect()
	check(hud.unleash.visible and unleash_rect.end.x <= hud.size.x + 1.0 and unleash_rect.position.x >= 0.0, "UNLEASH fits inside the ready bar")
	check(hud.ability_bar.visible and hud.ability_bar.editable, "the three ability slots show under the battlefield before a raid")
	check(hud.campaign_button.visible and hud.warband_button.visible and hud.arsenal_button.visible, "camp tabs sit on the ready bar")
	check(main.progress.loadout[0] == "rally_banner" and main.progress.loadout[1] == "" and main.progress.loadout[2] == "", "milestone starts with Rally Banner only")
	check(hud.ability_bar.slots[0] == "rally_banner" and hud.ability_bar.slots[1] == "" and hud.ability_bar.slots[2] == "", "ready bar slots mirror the loadout")
	# Clicking an empty ready slot opens the picker of unlocked verbs.
	check(hud.ability_bar.try_activate(1), "clicking a ready slot asks to edit it")
	await process_frame
	check(hud.loadout_picker.visible and hud.picker_list.get_child_count() == 2, "picker lists unlocked verbs plus an empty slot")
	check(hud.picker_list.get_child(0).text.contains("Rally Banner"), "picker offers only unlocked verbs")
	hud.close_loadout_picker()
	main.progress.reserve = 5
	main._prepare_raid()
	main._start_raid()
	await process_frame
	check(not hud.top_bar.visible, "campaign bar hides during a raid")
	check(hud.royal_favor_panel.visible and hud.royal_favor_label.text.contains("ROYAL FAVOR"), "Royal Favor meter appears during an active raid")
	main.kingdom._process(5.0)
	main._refresh_hud()
	check(is_equal_approx(main.kingdom.favor, 0.0), "Royal Favor HUD remains unchanged without Kingdom kills")
	main.kingdom.award_kills({Units.GOBLIN: 5})
	main._refresh_hud()
	check(is_equal_approx(hud.royal_favor_bar.value, 5.0) and hud.royal_favor_label.text.contains("EARNED FROM KILLS"), "Royal Favor HUD follows kill-earned Favor")
	check(hud.ability_bar.visible and not hud.ability_bar.editable, "ability bar shows in cast mode during a raid")
	main._on_defenders_damaged(4, Vector2(500, 500))
	check(main.loot.count == 2, "damaging defenders shakes Scrap loose")
	# Rally Banner arms a ground-targeting mode and casts on the next click.
	check(hud.trigger_ability(0), "Rally Banner can be armed")
	check(hud.ability_bar.armed == 0, "Rally Banner waits for a ground target")
	check(main.swarm.banner_time == 0.0, "arming Banner does not cast it yet")
	check(hud.trigger_ability(0) and hud.ability_bar.armed == -1, "pressing the hotkey again cancels targeting")
	check(not hud.trigger_ability(1), "empty loadout slot cannot be activated")
	check(hud.trigger_ability(0) and hud.ability_bar.armed == 0, "Banner arms again")
	var cast_point: Vector2 = main.navigation.spawn_position + Vector2(80, 0)
	if not main.navigation._safe(cast_point, 6.0):
		cast_point = main.navigation.relocate(cast_point)
	check(main._cast_ability(0, cast_point), "left-click casts the armed Banner")
	check(main.swarm.banner_time > 0.0 and main.swarm.banner_pos.distance_to(cast_point) < 1.0, "Banner plants at the target")
	check(is_equal_approx(hud.banner_radius, main.swarm.banner_radius) and is_equal_approx(hud.banner_total, main.swarm.banner_duration), "HUD banner ring and timer mirror the cast Banner")
	check(hud.ability_bar.cooldown_left[0] > 0.0 and hud.ability_bar.armed == -1, "casting starts the cooldown and ends targeting")
	check(not hud.trigger_ability(0), "Banner cannot be reused while cooling down")
	check(not main._cast_ability(0, cast_point), "casting again while cooling down is refused")
	for frame in range(6):
		await physics_frame
	var tint_keys := {}
	var size_keys := {}
	for i in range(main.swarm.count):
		tint_keys[main.swarm.tints[i].to_rgba32()] = true
		size_keys[snappedf(main.swarm.size_jitter[i], 0.01)] = true
	check(main.swarm.count >= 3, "raid spawns goblins")
	check(tint_keys.size() > 1, "goblins are individually tinted")
	check(size_keys.size() > 1, "goblins come in slightly different sizes")
	main._prepare_raid()
	main._start_raid()
	await process_frame
	check(hud.trigger_ability(0) and hud.ability_bar.armed == 0, "cooldowns reset when a new raid starts")
	# A failed raid still banks the Scrap its goblins shook loose.
	main._on_fallen(PackedVector2Array([Vector2(100, 100), Vector2(120, 100)]))
	main._finish_raid(false, "test")
	await process_frame
	check(main.phase == main.RaidPhase.DEFEAT, "finishing without the gate ends in defeat")
	check(main.progress.bank == 2, "a failed raid still banks Scrap")
	check(main.progress.trophies == 0, "a failed raid pays no Trophies")
	check(not hud.ability_bar.visible, "ability bar hides after the raid")
	check(hud.result_panel.visible, "result panel shows after the raid")
	check(hud.result_kingdom_stats.visible and hud.result_kingdom_stats.text.contains("ROYAL FAVOR"), "raid result shows Royal Favor generated, spent and remaining")
	# Winning pays Trophies for the first clear and any challenge medals.
	main.progress.reserve = 5
	main.progress.deploy_count = -1
	main._prepare_raid()
	main._start_raid()
	main.raid_elapsed = 20.0
	main._finish_raid(true, "The gate has fallen!")
	await process_frame
	check(main.phase == main.RaidPhase.VICTORY, "taking the gate ends in victory")
	check(main.progress.is_cleared(0) and main.progress.trophies == 3, "first clear and both medals pay 3 Trophies")
	check(main.progress.unlocked_level >= 1, "winning unlocks the next map")
	check(hud.trophy_chip.text == "Trophies 3", "HUD trophy chip shows the reward")
	check(main.result_reason.contains("Trophies"), "result text mentions the Trophies earned")
	main.queue_free()
	await process_frame

func _test_banner_and_camp() -> void:
	print("Camp hub, pre-raid loadout picker, Banner routing and Rock Lobber")
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	main.save_progress = false
	main.start_level = 0
	root.add_child(main)
	await process_frame
	await process_frame
	main.progress.bank = 10
	main._open_camp("campaign")
	await process_frame
	check(main.camp.visible and not main.hud.visible, "camp opens as a full screen hub")
	check(main.camp.tab == "campaign" and main.camp.campaign_scroll.visible, "campaign tab opens first")
	check(not main.camp.warband_scroll.visible and not main.camp.arsenal_panel.visible, "other tabs start hidden")
	check(main.camp.campaign_list.get_child_count() == 3, "campaign tab lists all three maps")
	main.camp.set_tab("warband")
	await process_frame
	check(main.camp.warband_scroll.visible and not main.camp.campaign_scroll.visible, "warband tab switches content")
	check(not main.camp.has_method("_cycle_loadout"), "Warband no longer edits the ability loadout")
	check(main.camp.recruit.text.contains("+5") and main.camp.recruit.text.contains("10"), "warband shows the current Reserve batch and price")
	main.camp._recruit()
	check(main.progress.reserve == 10 and main.progress.bank == 0, "warband recruits 5 Reserve points")
	main.progress.reserve = 100
	main.progress.deploy_count = -1
	main.progress.trophies = 2
	check(main.progress.buy_node("tank_orc"), "Tank Orc unlock can be purchased in progression")
	main.camp.refresh()
	check(not main.camp.tank_orc_plus.disabled and main.camp.tank_orc_count.text == "0/20", "Warband exposes the unlocked Tank Orc selector when the budget can afford one")
	main.camp._adjust_tank_orc_cap(2)
	check(main.progress.tank_orc_cap == 2 and main.camp.tank_orc_count.text == "2/20", "Warband +/- controls spend 40 Reserve on two Tank Orcs")
	check(main.camp.composition_label.text.contains("60 Goblins") and main.camp.composition_label.text.contains("62 units"), "Warband fills leftover Reserve with regular Goblins")
	main.camp._adjust_tank_orc_cap(-2)
	main.progress.trophies = 2
	check(main.progress.buy_node("sapper"), "Sapper unlock can be purchased in progression")
	main.camp.refresh()
	check(not main.camp.sapper_plus.disabled and main.camp.sapper_count.text == "1/30", "Warband exposes the Sapper preference selector after unlocking it")
	main.camp._adjust_sapper_cap(2)
	check(main.progress.sapper_cap == 3 and main.camp.sapper_count.text == "3/30", "Sapper preference is retained as a global roster cap")
	var before: int = main.progress.reserve
	main.progress.bank = main.progress.recruit_cost()
	main.camp._recruit()
	check(main.progress.reserve == before + 5 and main.progress.bank == 0, "warband recruiting adds Reserve points")
	main.camp._deploy_changed(3.0)
	check(main.progress.selected_budget() == 3 and main.progress.selected_unit_count() == 3, "warband slider sets the raid Reserve budget")
	main.camp.set_tab("arsenal")
	await process_frame
	check(main.camp.arsenal_panel.visible and not main.camp.warband_scroll.visible, "arsenal tab shows the radial tree panel")
	check(main.camp.detail_medallion != null and main.camp.detail_medallion.visible, "arsenal details show an ornate medallion panel")
	main.progress.trophies = 2
	main.camp.selected = "rock_lobber"
	main.camp.refresh()
	check(not main.camp.buy.disabled and main.camp.buy.text.contains("Trophies"), "trophy node shows a Trophies price in the Arsenal")
	main.camp._buy()
	check(main.progress.has("rock_lobber") and main.progress.trophies == 0, "buying a trophy node in camp spends Trophies")
	check(main.camp.buy.disabled and main.camp.buy.text == "Maxed", "bought trophy node shows as maxed")
	main._close_camp()
	await process_frame
	check(not main.camp.visible and main.hud.visible, "closing camp returns to the battlefield")
	check(main.hud.ability_bar.visible and main.hud.ability_bar.editable, "ready ability slots are editable on the battlefield")
	check(main.hud.ability_bar.slots[0] == "rally_banner" and main.hud.ability_bar.slots[1] == "", "rail slots start with the free Banner")
	# Equip the unlocked verb from the pre-raid bottom slot picker.
	check(main.hud.ability_bar.try_activate(1), "clicking the second ready slot opens its picker")
	await process_frame
	check(main.hud.loadout_picker.visible and main.hud.picker_list.get_child_count() == 3, "picker lists both unlocked verbs plus empty")
	main.hud._pick_loadout(1, "rock_lobber")
	check(main.progress.loadout[0] == "rally_banner" and main.progress.loadout[1] == "rock_lobber", "picker equips the unlocked verb into slot 2")
	check(main.hud.ability_bar.slots[1] == "rock_lobber" and not main.hud.loadout_picker.visible, "HUD ability bar immediately picks up the edited loadout")
	# Equipping the same verb to another slot moves it rather than duplicating.
	main.hud._open_loadout_picker(2)
	main.hud._pick_loadout(2, "rock_lobber")
	check(main.progress.loadout[1] == "" and main.progress.loadout[2] == "rock_lobber", "equipping a verb already slotted moves it")
	main.hud._open_loadout_picker(1)
	main.hud._pick_loadout(1, "rock_lobber")
	check(main.progress.loadout[1] == "rock_lobber" and main.progress.loadout[2] == "", "move it back to slot 2 for the raid")
	# Banner steering builds a real route field toward the planted point.
	main.progress.reserve = 30
	main.progress.deploy_count = -1
	main._prepare_raid()
	main._start_raid()
	for i in range(10):
		await physics_frame
	var spawn: Vector2 = main.navigation.spawn_position
	var gate: Vector2 = main.navigation.gate_position
	var dir := (gate - spawn).normalized()
	var side := dir.orthogonal()
	var bp := spawn + side * 70.0 + dir * 20.0
	if not main.navigation._safe(bp, 8.0):
		bp = main.navigation.relocate(bp)
	var before_sum := 0.0
	var samples: int = main.swarm.count
	for i in range(main.swarm.count):
		before_sum += main.swarm.positions[i].distance_to(bp)
	check(main._cast_ability(0, bp), "Rally Banner can be cast on an open point")
	check(main.navigation.rally_goal.distance_to(bp) < 1.0 and not main.navigation.rally_samples.is_empty(), "Banner builds a rally flow field instead of a pull")
	for i in range(45):
		await physics_frame
	var after_sum := 0.0
	for i in range(main.swarm.count):
		after_sum += main.swarm.positions[i].distance_to(bp)
	check(samples > 0 and main.swarm.count > 0 and after_sum / float(main.swarm.count) < before_sum / float(samples), "goblins inside the Banner circle route toward the planted point")
	var redirected := 0
	for i in range(main.swarm.count):
		if int(main.swarm.rally_state[i]) > 0:
			redirected += 1
	check(redirected > 0, "goblins latch onto the alternate Banner route")
	check(main.swarm.banner_time > 0.0 and main.swarm.banner_time < main.swarm.banner_duration, "Banner duration ticks down")
	main.swarm.place_banner(main.swarm.banner_pos, 0.05, 190.0)
	for i in range(5):
		await physics_frame
	check(main.swarm.banner_time == 0.0 and main.navigation.rally_goal == Vector2.INF, "Banner expires and clears its rally field")
	# Rock Lobber hurts and stuns human defenders, never the player's horde.
	var warden = main.defenses.wardens[0]
	var warden_global: Vector2 = main.defenses.to_global(warden.pos)
	var warden_hp := float(warden.health)
	var goblin_count: int = main.swarm.count
	check(main.hud.trigger_ability(1) and main.hud.ability_bar.armed == 1, "Rock Lobber arms ground targeting")
	check(main._cast_ability(1, warden_global), "Rock Lobber casts at a defender")
	check(float(warden.health) < warden_hp and float(warden.stun) > 0.0, "Rock Lobber damages and stuns defenders in the blast")
	check(main.defenses.impacts.size() > 0, "Rock Lobber spawns a boulder impact FX")
	check(main.swarm.count == goblin_count, "Rock Lobber does not kill the player's own goblins")
	check(main.hud.ability_bar.cooldown_left[1] > 0.0, "Rock Lobber starts its cooldown")
	main.queue_free()
	await process_frame

func _test_reported_fixes() -> void:
	print("Reported fixes: draw order, Men-at-Arms size, Warband sliders, archer wardens, pause/cancel")
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	main.save_progress = false
	main.start_level = 0
	root.add_child(main)
	await process_frame
	await process_frame

	# Draw order: horde below defenses and human troops; FX stay readable above.
	var swarm_z: int = main.swarm.z_index
	var defenses_z: int = main.defenses.z_index
	var humans_z: int = main.human_army.z_index
	check(defenses_z > swarm_z, "defenses draw above the goblin horde")
	check(humans_z > swarm_z, "Kingdom human troops draw above the goblin horde")
	var swarm_fx: Node2D = main.swarm.get_node("FX")
	var defense_fx: Node2D = main.defenses.get_node("FX")
	check(swarm_z + swarm_fx.z_index > maxi(defenses_z, humans_z), "goblin combat FX draw above defenders and humans")
	check(defenses_z + defense_fx.z_index > swarm_z, "defense combat FX draw above the horde")
	var tank_renderer = main.swarm.get_node_or_null("TankOrcRenderer")
	var archer_renderer = main.swarm.get_node_or_null("GoblinArcherRenderer")
	check(tank_renderer == null or swarm_z + tank_renderer.z_index <= mini(defenses_z, humans_z), "Tank Orc sprites stay below defenses and human troops")
	check(archer_renderer == null or swarm_z + archer_renderer.z_index <= mini(defenses_z, humans_z), "Goblin Archer sprites stay below defenses and human troops")

	# Men-at-Arms should read at a similar scale to knights instead of tiny tokens.
	var quad: QuadMesh = main.human_army.multimesh.mesh as QuadMesh
	var human_texture: Texture2D = main.human_army.texture
	var texture_ratio: float = float(human_texture.get_width()) / float(maxi(1, human_texture.get_height()))
	var men_scale: float = float(HumanUnits.get_definition(HumanUnits.MEN_AT_ARMS).get("visual_scale", 1.0))
	check(quad != null and quad.size.y >= 26.0 and is_equal_approx(quad.size.x / quad.size.y, texture_ratio), "Men-at-Arms sprite quad preserves texture aspect and uses a larger height")
	check(quad != null and quad.size.y * men_scale >= 28.0, "Men-at-Arms render at a knight-like visual scale")

	# Warband specialist rows expose sliders alongside the +/- buttons.
	main._open_camp("warband")
	await process_frame
	check(not main.camp.tank_orc_slider.editable and not main.camp.sapper_slider.editable and not main.camp.goblin_archer_slider.editable, "locked specialist sliders are disabled")
	main.progress.trophies = 6
	check(main.progress.buy_node("tank_orc") and main.progress.buy_node("sapper") and main.progress.buy_node("goblin_archer"), "specialist Trophy unlocks can be purchased for slider checks")
	main.camp.refresh()
	check(main.camp.tank_orc_slider.editable and main.camp.sapper_slider.editable and main.camp.goblin_archer_slider.editable, "unlocked specialist sliders become editable")
	main.camp.tank_orc_slider.value = 3.0
	check(main.progress.tank_orc_cap == 3 and is_equal_approx(main.camp.tank_orc_slider.value, 3.0) and main.camp.tank_orc_count.text == "3/20", "Tank Orc slider updates the preferred cap and label")
	main.camp.sapper_slider.value = 5.0
	check(main.progress.sapper_cap == 5 and is_equal_approx(main.camp.sapper_slider.value, 5.0) and main.camp.sapper_count.text == "5/30", "Sapper slider updates the preferred cap and label")
	main.camp.goblin_archer_slider.value = 4.0
	check(main.progress.goblin_archer_cap == 4 and is_equal_approx(main.camp.goblin_archer_slider.value, 4.0) and main.camp.goblin_archer_count.text == "4/16", "Goblin Archer slider updates the preferred cap and label")
	main.camp._adjust_tank_orc_cap(-1)
	check(main.progress.tank_orc_cap == 2 and is_equal_approx(main.camp.tank_orc_slider.value, 2.0), "Tank Orc +/- buttons stay in sync with the slider")
	main._close_camp()
	await process_frame

	# Goblin Archers can target and kill wardens, not only archer towers.
	main._prepare_raid()
	main._start_raid()
	await process_frame
	var tower_alive: Array = []
	for tower in main.defenses.towers:
		tower_alive.append(bool(tower.alive))
		tower.alive = false
	var warden = main.defenses.wardens[0]
	var warden_world: Vector2 = main.defenses.to_global(warden.pos)
	var probe_from: Vector2 = warden_world + Vector2(4.0, 0.0)
	var archer_target: Vector2 = main.defenses.nearest_archer_target(probe_from, SwarmScript.ARCHER_RANGE)
	check(archer_target.distance_to(warden_world) < 1.0, "Goblin Archer target scan includes living wardens in range")
	var warden_hp := float(warden.health)
	check(main.defenses.goblin_archer_shot(probe_from, warden_world, 1.0), "Goblin Archer arrow launches at a warden target")
	main.defenses._update_goblin_arrows(0.05)
	check(is_equal_approx(float(warden.health), maxf(0.0, warden_hp - 1.0)), "Goblin Archer arrows damage wardens")
	warden.health = 0.25
	var blood_before: int = main.blood.count
	var knight_kills_before: int = main.defenses.knight_kills
	main.defenses.goblin_archer_shot(probe_from, warden_world, 1.0)
	main.defenses._update_goblin_arrows(0.05)
	check(not bool(warden.alive) and main.blood.count == blood_before + 1 and main.defenses.knight_kills == knight_kills_before, "a Goblin Archer arrow can fell a warden and report the fallen defender without counting a knight kill")
	# The Swarm's archer firing loop itself routes through the warden target scan.
	var warden2 = main.defenses.wardens[1]
	var warden2_world: Vector2 = main.defenses.to_global(warden2.pos)
	var archer_world := Vector2.INF
	for offset in [Vector2(30.0, 0.0), Vector2(-30.0, 0.0), Vector2(0.0, 30.0), Vector2(0.0, -30.0), Vector2(45.0, 0.0), Vector2(-45.0, 0.0)]:
		var candidate: Vector2 = warden2_world + offset
		if main.navigation.geometry.safe(main.navigation.layout.to_local(candidate), 8.0) and main.defenses._archer_line_of_sight_clear(candidate, warden2_world):
			archer_world = candidate
			break
	if archer_world != Vector2.INF:
		main.swarm.clear_swarm()
		main.swarm.running = true
		main.swarm.target = 1
		main.swarm.spawned = 1
		main.swarm._append_unit(main.swarm.to_local(archer_world), Units.GOBLIN_ARCHER)
		main.swarm.archer_scan_timers[0] = 0.0
		main.swarm.archer_attack_cooldowns[0] = 0.0
		var arrows_before: int = main.defenses.goblin_arrows.size()
		main.swarm._physics_process(1.0 / 30.0)
		check(main.defenses.goblin_arrows.size() > arrows_before, "Goblin Archers fire their bow when the nearest target is a warden")
	else:
		check(false, "a clear archer firing position exists near a warden")
	for tower_index in range(main.defenses.towers.size()):
		main.defenses.towers[tower_index].alive = tower_alive[tower_index]

	# Pause freezes the raid and Cancel Raid returns to READY without credit.
	main._prepare_raid()
	main._start_raid()
	await process_frame
	await physics_frame
	var elapsed_before: float = main.raid_elapsed
	var sim_before: float = main.swarm.sim_time
	var pause_event := InputEventKey.new()
	pause_event.keycode = KEY_P
	pause_event.pressed = true
	main._unhandled_key_input(pause_event)
	await process_frame
	check(paused and main.hud.paused and main.hud.pause_overlay.visible, "P pauses the raid and shows the pause overlay")
	await physics_frame
	await physics_frame
	check(is_equal_approx(main.raid_elapsed, elapsed_before) and is_equal_approx(main.swarm.sim_time, sim_before), "paused raid stops advancing simulation and raid timers")
	main._resume_raid()
	check(not paused and not main.hud.paused and not main.hud.pause_overlay.visible, "resuming closes the pause overlay")
	await physics_frame
	check(main.raid_elapsed > elapsed_before and main.swarm.sim_time > sim_before, "resuming continues the raid")
	var bank_before: int = main.progress.bank
	var trophies_before: int = main.progress.trophies
	main.raid_earned = 40
	main._pause_raid()
	main._cancel_raid()
	check(not paused and main.phase == main.RaidPhase.READY, "Cancel Raid unpauses and returns to READY")
	check(main.swarm.count == 0 and main.human_army.count == 0 and not main.defenses.running, "Cancel Raid clears the horde, human army and defense simulation")
	check(main.progress.bank == bank_before and main.progress.trophies == trophies_before and not main.progress.is_cleared(0), "Cancel Raid awards no Scrap, Trophies or map clear")
	check(is_equal_approx(main.kingdom.favor, 0.0) and not main.kingdom.raid_active, "Cancel Raid discards Royal Favor progress")
	check(not main.hud.pause_overlay.visible and main.hud.top_bar.visible and not main.hud.result_panel.visible, "Cancel Raid returns to the ready HUD without a result panel")
	main.queue_free()
	await process_frame

func _test_warboss_and_horde() -> void:
	print("Abilities: Waaagh! Warboss, Call Horde and command upgrades")
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	main.save_progress = false
	main.start_level = 0
	root.add_child(main)
	await process_frame
	await process_frame
	var p = main.progress
	p._set_rank("rock_lobber", 1)
	p._set_rank("warboss", 1)
	p._set_rank("call_horde", 1)
	p._set_rank("warboss_roar", 1)
	p._set_rank("war_horn", 1)
	p._set_rank("cunning", 1)
	p._set_rank("quick_commands", 1)
	check(p.unlocked_abilities().size() == 4, "trophy unlocks expose all four verbs")
	check(is_equal_approx(p.cooldown_multiplier(), 0.80) and is_equal_approx(p.warboss_duration_bonus(), 3.0) and p.call_horde_bonus() == 15, "command nodes tune cooldowns and verb upgrades")
	# Equip three verbs through the pre-raid picker.
	for slot in range(3):
		main.hud._open_loadout_picker(slot)
		await process_frame
		check(main.hud.picker_list.get_child_count() == 5, "picker lists four unlocked verbs plus empty for slot %d" % (slot + 1))
		match slot:
			0:
				main.hud._pick_loadout(slot, "warboss")
			1:
				main.hud._pick_loadout(slot, "call_horde")
			2:
				main.hud._pick_loadout(slot, "rock_lobber")
	check(p.loadout[0] == "warboss" and p.loadout[1] == "call_horde" and p.loadout[2] == "rock_lobber", "three unlocked verbs fill the loadout")
	check(main.hud.ability_bar.slots[0] == "warboss" and main.hud.ability_bar.slots[1] == "call_horde" and main.hud.ability_bar.slots[2] == "rock_lobber", "HUD slots mirror the edited loadout")
	p.reserve = 12
	p.deploy_count = -1
	main._prepare_raid()
	main._start_raid()
	await process_frame
	check(is_equal_approx(main.hud.ability_bar.cooldown_scale, 0.80), "ability bar applies the command cooldown multiplier")
	# Call Horde once per raid, spawning 30 + War Horn bonus goblins at a point.
	var horde_point: Vector2 = main.navigation.spawn_position + Vector2(-20, 30)
	if not main.navigation._safe(horde_point, 8.0):
		horde_point = main.navigation.relocate(horde_point)
	var count_before: int = main.swarm.count
	check(main.hud.trigger_ability(1) and main.hud.ability_bar.armed == 1, "Call Horde arms ground targeting")
	check(main._cast_ability(1, horde_point), "Call Horde casts at a point")
	check(main.swarm.count == count_before + 45, "Call Horde spawns 30 + 15 War Horn goblins at the chosen point")
	check(main.swarm.positions[main.swarm.count - 1].distance_to(horde_point) < 100.0, "Call Horde goblins appear around the chosen point")
	check(main.hud.ability_bar.cooldown_left[1] == INF and not main.hud.ability_bar.can_cast(1), "Call Horde is once per raid")
	check(not main._cast_ability(1, horde_point), "Call Horde refuses a second cast")
	# Waaagh!: Warboss advances, cleaves defenders, is hurt by them and can fall.
	var warden = main.defenses.wardens[0]
	var wpos: Vector2 = main.defenses.to_global(warden.pos)
	check(main.defenses.wardens.size() >= 2 and main.defenses.towers.size() > 0, "Outpost fields wardens and towers")
	var warden_hp := float(warden.health)
	check(main.hud.trigger_ability(0) and main.hud.ability_bar.armed == 0, "Waaagh! arms ground targeting")
	var boss_cast_point: Vector2 = wpos + Vector2(24, 0)
	if not main.navigation._safe(boss_cast_point, 8.0):
		boss_cast_point = main.navigation.relocate(boss_cast_point)
	check(main._cast_ability(0, boss_cast_point), "Waaagh! summons a Warboss")
	check(main.swarm.warboss_active and is_equal_approx(main.swarm.warboss_duration, 17.0), "Warboss stays for 14s + 3s Warboss Roar")
	check(is_equal_approx(main.swarm.warboss_hp, main.swarm.warboss_max_hp) and main.swarm.warboss_max_hp > 0.0, "Warboss arrives at full health")
	check(main.hud.warboss_active and is_equal_approx(main.hud.warboss_total, 17.0), "HUD receives the Warboss state and timer")
	# A nearby goblin should bend into the Warboss orbit instead of following only the gate flow.
	main.swarm.warboss_pos = horde_point
	var orbit_flow: Vector2 = main.navigation.flow_at(horde_point).normalized()
	var orbit_point := Vector2.INF
	if orbit_flow.length_squared() > 0.5:
		for distance in [20.0, 16.0, 24.0, 12.0, 28.0]:
			for side in [1.0, -1.0]:
				var candidate: Vector2 = horde_point + orbit_flow.orthogonal() * distance * side
				if main.navigation._safe(candidate, main.swarm.ball_radius):
					orbit_point = candidate
					break
			if orbit_point != Vector2.INF:
				break
	if orbit_point != Vector2.INF and main.swarm.count > 0:
		while main.swarm.count > 1:
			main.swarm._remove_at(main.swarm.count - 1)
		main.swarm.spawned = main.swarm.target
		main.swarm.positions[0] = orbit_point
		main.swarm.previous[0] = orbit_point
		main.swarm.velocities[0] = Vector2.ZERO
		main.swarm.knockback[0] = Vector2.ZERO
		main.swarm.flow_cache[0] = main.navigation.flow_at(orbit_point)
		main.swarm.cushion_cache[0] = Vector2.ZERO
		main.swarm.engage_cache[0] = Vector2.INF
		main.swarm.rally_state[0] = 0
		main.swarm.acc_density.fill(0)
		main.swarm.acc_vx.fill(0.0)
		main.swarm.acc_vy.fill(0.0)
		main.swarm.active_cells.clear()
		main.swarm._rebuild_hash()
		var straight_flow: Vector2 = main.navigation.flow_at(orbit_point).normalized()
		main.swarm._physics_process(1.0 / 30.0)
		var orbit_motion: Vector2 = main.swarm.positions[0] - orbit_point
		check(orbit_motion.length_squared() > 0.01 and orbit_motion.normalized().dot(straight_flow) < 0.98, "goblins near the Warboss curve into his orbit")
	else:
		check(false, "a safe test position exists within the Warboss aura")
	# Put the axe in reach so the cleave is deterministic.
	main.swarm.warboss_pos = wpos
	main.defenses.warboss_swing_timer = 0.70
	var loot_before: int = main.loot.count
	main.defenses._update_warboss(0.05)
	check(float(warden.health) == maxf(0.0, warden_hp - 4.0), "Warboss cleave damages a nearby warden for 4")
	check(main.defenses.warboss_slash > 0.0, "Warboss cleave plays an axe sweep FX")
	check(main.loot.count > loot_before, "Warboss cleaving a defender shakes Scrap loose")
	# Wardens hit back when the Warboss is in reach.
	var boss_hp := float(main.swarm.warboss_hp)
	main.defenses._update_wardens(0.5)
	check(float(main.swarm.warboss_hp) < boss_hp, "a warden in reach chips away at the Warboss")
	# Tower also fires on the Goblin boss when he enters range.
	var tower = main.defenses.towers[0]
	main.swarm.warboss_pos = main.defenses.to_global(tower.pos) + Vector2(20, 0)
	boss_hp = float(main.swarm.warboss_hp)
	main.defenses._update_towers(0.5)
	check(float(main.swarm.warboss_hp) < boss_hp, "an archer tower in range shoots the Warboss")
	# Defenders can bring him down; falling clears the HUD state.
	main.swarm.damage_warboss(999.0)
	await process_frame
	check(not main.swarm.warboss_active and not main.hud.warboss_active, "Warboss falls when his health is emptied")
	# Rock Lobber can destroy a low-health defender; knights respawn.
	var soldier_alive: bool = false
	for soldier in main.defenses.soldiers:
		if bool(soldier.alive):
			soldier.health = 1.0
			main.defenses.rock_impact(main.defenses.to_global(soldier.pos), 74.0, 3.0, 2.2)
			check(not bool(soldier.alive) and float(soldier.respawn_timer) > 0.0, "Rock Lobber can fell a knight, who starts respawning")
			soldier_alive = true
			break
	check(soldier_alive, "Outpost knight tower dispatched soldiers")
	var tower_hp := float(main.defenses.towers[0].health)
	main.defenses.rock_impact(main.defenses.to_global(main.defenses.towers[0].pos), 74.0, 3.0, 2.2)
	check(float(main.defenses.towers[0].health) == tower_hp - 3.0 and float(main.defenses.towers[0].stun) > 0.0, "Rock Lobber damages and stuns an archer tower")
	# Victory bonuses from Horde/Scrap branches pay out and stack.
	p._set_rank("spoils_of_war", 1)
	p._set_rank("war_chest", 1)
	p.bank = 0
	p.trophies = 0
	p.reserve = 10
	p.deploy_count = -1
	main._prepare_raid()
	main._start_raid()
	main._credit_scrap(20)
	main.raid_elapsed = 20.0
	main._finish_raid(true, "The gate has fallen!")
	await process_frame
	check(p.reserve == 12, "Spoils of War adds 2 Reserve points to the Warband on victory")
	check(p.bank == 24, "War Chest adds +4 flat victory Scrap on top of raid Scrap")
	main.queue_free()
	await process_frame

func _cone_hits(swarm, center: Vector2, dir: Vector2, radius: float, half_angle: float) -> int:
	var hits := 0
	var limit := cos(half_angle)
	for i in range(swarm.count):
		var offset: Vector2 = swarm.positions[i] - center
		var d2 := offset.length_squared()
		if d2 <= radius * radius and (d2 <= 1.0 or dir.dot(offset) >= limit * sqrt(d2)):
			hits += 1
	return hits
