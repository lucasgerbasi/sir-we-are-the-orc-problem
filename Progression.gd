extends RefCounted

const Abilities = preload("res://Abilities.gd")
const Units = preload("res://Units.gd")

const PATH := "user://raid_progress.cfg"
const SAVE_VERSION := 13
const TREE_SIZE := Vector2(1600, 900)
const TREE_CENTER := Vector2(800, 450)
const MAPS := ["res://maps/Outpost.tscn", "res://maps/BriarPass.tscn", "res://maps/Citadel.tscn"]
const NAMES := ["Muddy Turnip Outpost", "Briar Pass", "Royal Citadel"]
const TROPHY_NAMES := ["Captain's Pennant", "Warden's Sigil", "King's Crown"]
const GATE_HP := [24, 40, 80]
const START_RESERVE := 5
const MAX_RESERVE := 4000
const MAX_TANK_ORC_CAP := 20
const MAX_SAPPER_CAP := 30
const MAX_GOBLIN_ARCHER_CAP := 16
const DEBUG_RESOURCE_BALANCE := 999999
const RECRUIT_BATCH := 5
const LOADOUT_SIZE := 3
const CHALLENGES := {
	0: [
		{"id": "outpost_swift", "name": "Swift Raid", "desc": "Take the Outpost in 45 seconds or less.", "kind": "time", "value": 45.0},
		{"id": "outpost_small", "name": "Thin Ranks", "desc": "Take the Outpost with 40 units or fewer.", "kind": "deploy", "value": 40},
	],
	1: [
		{"id": "briar_swift", "name": "Break the Pass", "desc": "Take Briar Pass in 60 seconds or less.", "kind": "time", "value": 60.0},
		{"id": "briar_clean", "name": "Cheap Victory", "desc": "Take Briar Pass with fewer than 30 units fallen.", "kind": "fallen", "value": 30},
	],
	2: [
		{"id": "citadel_swift", "name": "Crownfall", "desc": "Take the Citadel in 90 seconds or less.", "kind": "time", "value": 90.0},
		{"id": "citadel_thrifty", "name": "Skeleton Crew", "desc": "Take the Citadel with 160 units or fewer.", "kind": "deploy", "value": 160},
	],
}
const RECRUIT_BASE_COST := 2
const RECRUIT_SURGE := 50
const PATIENT_SURGE := 80
const BRANCH_COLORS := {
	"root": Color("c8d98a"),
	"green": Color("7fbf6a"),
	"yellow": Color("efd25a"),
	"purple": Color("a888e8"),
	"trophy": Color("d08ac4"),
}
const BRANCH_LAYOUT := {
	"trophy": {"name": "VERBS", "angle": -90.0, "color": Color("d08ac4")},
	"purple": {"name": "COMMAND", "angle": 0.0, "color": Color("a888e8")},
	"green": {"name": "HORDE", "angle": 90.0, "color": Color("7fbf6a")},
	"yellow": {"name": "SCRAP", "angle": 180.0, "color": Color("efd25a")},
}
const NODES := {
	"tank_orc": {"name": "Tank Orc", "kind": "major", "branch": "trophy", "pos": Vector2(1010, 300), "requires": "", "cost": 2, "max": 1, "glyph": "shield", "currency": "trophy", "desc": "Unlock Tank Orcs: slow, heavily armored bruisers that draw Archer, Warden and Knight attention. Each costs 20 Reserve."},
	"sapper": {"name": "Sapper", "kind": "major", "branch": "trophy", "pos": Vector2(1135, 250), "requires": "", "cost": 2, "max": 1, "glyph": "bomb", "currency": "trophy", "desc": "Unlock Sappers: trailing demolition goblins that ignore Rally Banner, seek reachable defenders or towers, and explode on death. Each costs 8 Reserve."},
	"goblin_archer": {"name": "Goblin Archer", "kind": "major", "branch": "trophy", "pos": Vector2(1250, 390), "requires": "", "cost": 2, "max": 1, "glyph": "bow", "currency": "trophy", "desc": "Unlock Goblin Archers: fragile ranged units that shoot nearby towers from the road, including towers outside the main route. Each costs 12 Reserve."},
	"rock_lobber": {"name": "Rock Lobber", "kind": "major", "branch": "trophy", "pos": Vector2(800, 320), "requires": "", "cost": 2, "max": 1, "glyph": "rock", "currency": "trophy", "desc": "Unlock Rock Lobber: hurl a boulder at defenders to damage, stun and smash them."},
	"warboss": {"name": "Waaagh!", "kind": "major", "branch": "trophy", "pos": Vector2(740, 215), "requires": "rock_lobber", "cost": 3, "max": 1, "glyph": "warboss", "currency": "trophy", "desc": "Unlock Waaagh!: summon a Warboss who cleaves defenders while the horde swirls around him."},
	"warboss_roar": {"name": "Warboss Roar", "kind": "notable", "branch": "trophy", "pos": Vector2(635, 175), "requires": "warboss", "cost": 14, "max": 1, "glyph": "horn", "desc": "Waaagh! lasts 3 seconds longer."},
	"call_horde": {"name": "Call Horde", "kind": "major", "branch": "trophy", "pos": Vector2(860, 155), "requires": "warboss", "cost": 4, "max": 1, "glyph": "horde", "currency": "trophy", "desc": "Unlock Call Horde: once per raid, call a pack of 30 goblins to a chosen point."},
	"war_horn": {"name": "War Horn", "kind": "notable", "branch": "trophy", "pos": Vector2(965, 125), "requires": "call_horde", "cost": 16, "max": 1, "glyph": "horn", "desc": "Call Horde calls 15 additional goblins."},
	"cunning": {"name": "Cunning", "kind": "major", "branch": "purple", "pos": Vector2(960, 450), "requires": "", "cost": 18, "max": 1, "glyph": "eye", "desc": "Ability cooldowns are 15% shorter."},
	"quick_commands": {"name": "Quick Commands", "kind": "minor", "branch": "purple", "pos": Vector2(1090, 385), "requires": "cunning", "cost": 8, "max": 2, "glyph": "", "desc": "Ability cooldowns are an extra 5% shorter per rank."},
	"tall_banner": {"name": "Tall Banner", "kind": "notable", "branch": "purple", "pos": Vector2(1090, 515), "requires": "cunning", "cost": 14, "max": 1, "glyph": "banner", "desc": "Rally Banner lasts 2 seconds longer and its rally circle is 15% larger."},
	"muster": {"name": "Muster", "kind": "major", "branch": "green", "pos": Vector2(800, 580), "requires": "", "cost": 10, "max": 1, "glyph": "group", "desc": "Recruit orders bring 7 Reserve points instead of 5."},
	"packed_camps": {"name": "Packed Camps", "kind": "minor", "branch": "green", "pos": Vector2(905, 650), "requires": "muster", "cost": 6, "max": 3, "glyph": "", "desc": "+1 Reserve point per recruit order per rank."},
	"tribal_call": {"name": "Tribal Call", "kind": "notable", "branch": "green", "pos": Vector2(985, 735), "requires": "packed_camps", "cost": 18, "max": 1, "glyph": "group", "desc": "+3 Reserve points per recruit order."},
	"cheap_recruits": {"name": "Cheap Recruits", "kind": "minor", "branch": "green", "pos": Vector2(855, 700), "requires": "muster", "cost": 10, "max": 1, "glyph": "", "desc": "Recruiting costs 1 less Scrap per Reserve point."},
	"patient_muster": {"name": "Patient Muster", "kind": "notable", "branch": "green", "pos": Vector2(750, 725), "requires": "muster", "cost": 16, "max": 1, "glyph": "coin", "desc": "Recruiting gets pricier every 80 Reserve points instead of every 50."},
	"spoils_of_war": {"name": "Spoils of War", "kind": "notable", "branch": "green", "pos": Vector2(695, 650), "requires": "muster", "cost": 12, "max": 1, "glyph": "chest", "desc": "Each victory adds 2 Reserve points to your Warband."},
	"tribal_alliance": {"name": "Tribal Alliance", "kind": "notable", "branch": "green", "pos": Vector2(605, 730), "requires": "spoils_of_war", "cost": 20, "max": 1, "glyph": "group", "desc": "Each victory adds 3 more Reserve points to your Warband."},
	"camp_kitchens": {"name": "Camp Kitchens", "kind": "minor", "branch": "green", "pos": Vector2(675, 765), "requires": "spoils_of_war", "cost": 6, "max": 2, "glyph": "", "desc": "Each victory adds +1 Reserve point to your Warband per rank."},
	"scavengers": {"name": "Scavengers", "kind": "major", "branch": "yellow", "pos": Vector2(640, 450), "requires": "", "cost": 16, "max": 1, "glyph": "coin", "desc": "Earn 25% extra Scrap at the end of each raid."},
	"war_chest": {"name": "War Chest", "kind": "minor", "branch": "yellow", "pos": Vector2(525, 385), "requires": "scavengers", "cost": 10, "max": 2, "glyph": "", "desc": "Each victory pays a flat +4 Scrap per rank."},
	"battle_tax": {"name": "Battle Tax", "kind": "notable", "branch": "yellow", "pos": Vector2(490, 455), "requires": "scavengers", "cost": 18, "max": 1, "glyph": "coin", "desc": "Damaging defenders shakes loose double Scrap."},
	"greedy_hands": {"name": "Greedy Hands", "kind": "minor", "branch": "yellow", "pos": Vector2(535, 525), "requires": "scavengers", "cost": 6, "max": 3, "glyph": "", "desc": "Earn +5% raid-end Scrap per rank."},
	"gold_nose": {"name": "Gold Nose", "kind": "notable", "branch": "yellow", "pos": Vector2(425, 575), "requires": "greedy_hands", "cost": 14, "max": 1, "glyph": "coin", "desc": "Earn +10% extra raid-end Scrap."},
}

var bank := 0
var trophies := 0
## Shared Warband currency. One Goblin costs 1 Reserve; specialists cost more.
var reserve := START_RESERVE
## Reserve points assigned to the next raid; -1 means use the entire Reserve.
var deploy_count := -1
var tank_orc_cap := 0
var sapper_cap := 0
var goblin_archer_cap := 0
var level := 0
var unlocked_level := 0
var ranks: Dictionary = {}
var skills: Array[String] = []
var cleared: Array[int] = []
var medals: Array[String] = []
var loadout: Array[String] = []
var enabled := true
var save_path := PATH
## Session-only cheat. Resource values are restored when disabled and are never serialized.
var debug_infinite_resources := false
var debug_resource_snapshot: Dictionary = {}

func _reset_defaults() -> void:
	debug_infinite_resources = false
	debug_resource_snapshot.clear()
	bank = 0
	trophies = 0
	reserve = START_RESERVE
	deploy_count = -1
	tank_orc_cap = 0
	sapper_cap = 0
	goblin_archer_cap = 0
	level = 0
	unlocked_level = 0
	ranks.clear()
	skills.clear()
	cleared.clear()
	medals.clear()
	loadout = default_loadout()

func load_state(should_save: bool = true) -> void:
	enabled = should_save
	_reset_defaults()
	if not enabled:
		return
	var config := ConfigFile.new()
	if config.load(save_path) != OK:
		return
	var version := int(config.get_value("meta", "version", 1))
	bank = maxi(0, int(config.get_value("raid", "scrap", 0)))
	reserve = clampi(int(config.get_value("raid", "reserve", START_RESERVE)), START_RESERVE, MAX_RESERVE)
	# Warband composition is global campaign state, not map-specific state.
	# Read the dedicated section first and fall back to Slice 2.3/2.4 saves.
	tank_orc_cap = clampi(int(config.get_value("warband", "tank_orc_cap", config.get_value("campaign", "tank_orc_cap", 0))), 0, MAX_TANK_ORC_CAP)
	sapper_cap = clampi(int(config.get_value("warband", "sapper_cap", config.get_value("campaign", "sapper_cap", 0))), 0, MAX_SAPPER_CAP)
	goblin_archer_cap = clampi(int(config.get_value("warband", "goblin_archer_cap", config.get_value("campaign", "goblin_archer_cap", 0))), 0, MAX_GOBLIN_ARCHER_CAP)
	level = clampi(int(config.get_value("campaign", "level", 0)), 0, MAPS.size() - 1)
	unlocked_level = clampi(int(config.get_value("campaign", "unlocked", 0)), level, MAPS.size() - 1)
	var saved_ranks = config.get_value("campaign", "ranks", {})
	if saved_ranks is Dictionary:
		for id in saved_ranks:
			_set_rank(str(id), int(saved_ranks[id]))
	var legacy_skills: Variant = config.get_value("campaign", "skills", [])
	if legacy_skills is Array:
		for skill_value in legacy_skills:
			var skill_id := str(skill_value)
			if NODES.has(skill_id) and node_rank(skill_id) <= 0:
				_set_rank(skill_id, 1)
	if not has("tank_orc"):
		tank_orc_cap = 0
	if not has("sapper"):
		sapper_cap = 0
	if not has("goblin_archer"):
		goblin_archer_cap = 0
	# Repair legacy/debug saves where an unlocked specialist was stored with a
	# zero preferred cap. Grant one editable slot once; current saves retain an
	# intentional zero selection.
	if version < 13:
		if has("tank_orc") and tank_orc_cap <= 0:
			tank_orc_cap = 1
		if has("sapper") and sapper_cap <= 0:
			sapper_cap = 1
		if has("goblin_archer") and goblin_archer_cap <= 0:
			goblin_archer_cap = 1
	deploy_count = clampi(int(config.get_value("warband", "deploy_count", config.get_value("campaign", "deploy_count", -1))), -1, reserve)
	if version >= 3:
		trophies = maxi(0, int(config.get_value("raid", "trophies", 0)))
		for value in config.get_value("campaign", "cleared", []):
			var map_index := int(value)
			if map_index >= 0 and map_index < MAPS.size() and not cleared.has(map_index):
				cleared.append(map_index)
		for value in config.get_value("campaign", "medals", []):
			var medal_id := str(value)
			if not medal_id.is_empty() and not medals.has(medal_id):
				medals.append(medal_id)
		loadout = ["", "", ""]
		var saved_loadout = config.get_value("campaign", "loadout", [])
		if saved_loadout is Array:
			for i in range(mini(LOADOUT_SIZE, saved_loadout.size())):
				var ability_id := str(saved_loadout[i])
				if ability_id.is_empty():
					continue
				if ability_unlocked(ability_id) and not loadout.has(ability_id):
					loadout[i] = ability_id
	else:
		for map_index in range(unlocked_level):
			if not cleared.has(map_index):
				cleared.append(map_index)
		trophies = cleared.size()
		save_state()
	var has_equipped := false
	for id in loadout:
		if not id.is_empty():
			has_equipped = true
	if not has_equipped:
		loadout[0] = Abilities.BANNER
	# Roster caps store the player's preferred composition. The effective
	# deployable count is calculated against the selected budget at display/spawn
	# time, so changing maps or budgets never silently erases the roster.
	if version < SAVE_VERSION:
		save_state()

func _set_rank(id: String, value: int) -> void:
	if not NODES.has(id):
		return
	var amount := clampi(value, 0, int(NODES[id].max))
	if amount <= 0:
		ranks.erase(id)
		skills.erase(id)
		return
	ranks[id] = amount
	if not skills.has(id):
		skills.append(id)

func save_state() -> void:
	if not enabled:
		return
	var config := ConfigFile.new()
	config.set_value("meta", "version", SAVE_VERSION)
	var saved_bank := bank
	var saved_trophies := trophies
	var saved_reserve := reserve
	if debug_infinite_resources:
		saved_bank = int(debug_resource_snapshot.get("bank", bank))
		saved_trophies = int(debug_resource_snapshot.get("trophies", trophies))
		saved_reserve = int(debug_resource_snapshot.get("reserve", reserve))
	config.set_value("raid", "scrap", saved_bank)
	config.set_value("raid", "trophies", saved_trophies)
	config.set_value("raid", "reserve", saved_reserve)
	config.set_value("campaign", "level", level)
	config.set_value("campaign", "unlocked", unlocked_level)
	config.set_value("campaign", "cleared", cleared)
	config.set_value("campaign", "medals", medals)
	config.set_value("campaign", "loadout", loadout)
	config.set_value("campaign", "ranks", ranks)
	config.set_value("campaign", "skills", skills)
	# Warband settings are stored separately from map progression so every
	# campaign map shares the same roster. Keep campaign mirrors for older builds.
	config.set_value("warband", "deploy_count", deploy_count)
	# Warband preferences are always saved as the player's current choices.
	# Infinite resources must never snapshot or roll back unit composition.
	config.set_value("warband", "tank_orc_cap", tank_orc_cap)
	config.set_value("warband", "sapper_cap", sapper_cap)
	config.set_value("warband", "goblin_archer_cap", goblin_archer_cap)
	config.set_value("campaign", "deploy_count", deploy_count)
	config.set_value("campaign", "tank_orc_cap", tank_orc_cap)
	config.set_value("campaign", "sapper_cap", sapper_cap)
	config.set_value("campaign", "goblin_archer_cap", goblin_archer_cap)
	if config.save(save_path) != OK:
		push_warning("Could not save campaign progress.")

func node_rank(id: String) -> int:
	return int(ranks.get(id, 0))

func has(id: String) -> bool:
	# Older saves sometimes retain the skills list while rank data is missing.
	return node_rank(id) > 0 or skills.has(id)

func node_currency(id: String) -> String:
	if not NODES.has(id):
		return "scrap"
	return str(NODES[id].get("currency", "scrap"))

func currency_balance(currency: String) -> int:
	if debug_infinite_resources:
		return DEBUG_RESOURCE_BALANCE
	return trophies if currency == "trophy" else bank

func set_debug_infinite_resources(enabled_now: bool) -> void:
	if enabled_now == debug_infinite_resources:
		return
	if enabled_now:
		debug_resource_snapshot = {
			"bank": bank,
			"trophies": trophies,
			"reserve": reserve,
			"selected_budget": selected_budget(),
		}
		# Filling Reserve for debugging must not silently enlarge a raid whose
		# budget was set to "all current Reserve". selected_budget() reads this
		# frozen value while the cheat is active; deploy_count itself is unchanged.
		debug_infinite_resources = true
		bank = DEBUG_RESOURCE_BALANCE
		trophies = DEBUG_RESOURCE_BALANCE
		reserve = MAX_RESERVE
	else:
		bank = int(debug_resource_snapshot.get("bank", bank))
		trophies = int(debug_resource_snapshot.get("trophies", trophies))
		reserve = int(debug_resource_snapshot.get("reserve", reserve))
		debug_infinite_resources = false
		debug_resource_snapshot.clear()
		save_state()

func unlock_everything() -> void:
	for id in NODES:
		_set_rank(str(id), int(NODES[id].max))
	unlocked_level = MAPS.size() - 1
	tank_orc_cap = MAX_TANK_ORC_CAP
	sapper_cap = MAX_SAPPER_CAP
	goblin_archer_cap = MAX_GOBLIN_ARCHER_CAP
	# Keep the player's current campaign selection, loadout and clear history.
	# All abilities are now available in the loadout picker and every map is open.
	save_state()

func node_cost(id: String) -> int:
	if not NODES.has(id):
		return 0
	return int(NODES[id].cost) * (node_rank(id) + 1)

func prerequisite_met(id: String) -> bool:
	if not NODES.has(id):
		return false
	var requirement: String = NODES[id].requires
	return requirement.is_empty() or has(requirement)

func can_buy_node(id: String) -> bool:
	if not NODES.has(id):
		return false
	if node_rank(id) >= int(NODES[id].max):
		return false
	return prerequisite_met(id) and currency_balance(node_currency(id)) >= node_cost(id)

func buy_node(id: String) -> bool:
	if not can_buy_node(id):
		return false
	var cost := node_cost(id)
	if not debug_infinite_resources:
		if node_currency(id) == "trophy":
			trophies -= cost
		else:
			bank -= cost
	_set_rank(id, node_rank(id) + 1)
	# A Trophy unlock should be immediately usable in Warband. Previously the
	# cap stayed at zero until the player pressed F7 or manually edited it.
	if id == "sapper" and sapper_cap <= 0:
		sapper_cap = 1
	elif id == "goblin_archer" and goblin_archer_cap <= 0:
		goblin_archer_cap = 1
	save_state()
	return true

func respec() -> void:
	for id in ranks.keys():
		if node_currency(id) == "trophy":
			continue
		var r := int(ranks[id])
		bank += int(NODES[id].cost) * r * (r + 1) / 2
	for id in ranks.keys():
		if node_currency(id) == "trophy":
			continue
		ranks.erase(id)
		skills.erase(id)
	save_state()

func owned_node_count() -> int:
	return ranks.size()

func owned_rank_count() -> int:
	var total := 0
	for id in ranks:
		total += int(ranks[id])
	return total

func total_rank_count() -> int:
	var total := 0
	for id in NODES:
		total += int(NODES[id].max)
	return total

func buy_reserve() -> bool:
	var cost := recruit_cost()
	var amount := recruit_amount()
	if currency_balance("scrap") >= cost and reserve < MAX_RESERVE:
		if not debug_infinite_resources:
			bank -= cost
		reserve = mini(MAX_RESERVE, reserve + amount)
		deploy_count = -1
		save_state()
		return true
	return false

func recruit_amount() -> int:
	var amount: int = RECRUIT_BATCH
	amount += 2 * node_rank("muster")
	amount += node_rank("packed_camps")
	amount += 3 * node_rank("tribal_call")
	return amount

func recruit_surge() -> int:
	return PATIENT_SURGE if has("patient_muster") else RECRUIT_SURGE

func recruit_cost() -> int:
	var per_point: int = RECRUIT_BASE_COST - node_rank("cheap_recruits") + int(reserve / float(recruit_surge()))
	return maxi(1, per_point) * recruit_amount()

func default_loadout() -> Array[String]:
	var result: Array[String] = []
	for i in range(LOADOUT_SIZE):
		result.append(Abilities.BANNER if i == 0 else "")
	return result

func ability_unlocked(id: String) -> bool:
	if id == Abilities.BANNER:
		return true
	return Abilities.DEFINITIONS.has(id) and NODES.has(id) and has(id)

func unlocked_abilities() -> Array[String]:
	var result: Array[String] = [Abilities.BANNER]
	for id in Abilities.DEFINITIONS:
		if id != Abilities.BANNER and ability_unlocked(str(id)):
			result.append(str(id))
	return result

func set_loadout_slot(index: int, id: String) -> bool:
	if index < 0 or index >= LOADOUT_SIZE:
		return false
	if not id.is_empty() and not ability_unlocked(id):
		return false
	if not id.is_empty():
		for i in range(LOADOUT_SIZE):
			if loadout[i] == id:
				loadout[i] = ""
	loadout[index] = id
	save_state()
	return true

func reward_multiplier() -> float:
	return 1.0 + 0.25 * node_rank("scavengers") + 0.05 * node_rank("greedy_hands") + 0.10 * node_rank("gold_nose")

func victory_scrap_bonus() -> int:
	return 4 * node_rank("war_chest")

func victory_reserve_bonus() -> int:
	return 2 * node_rank("spoils_of_war") + 3 * node_rank("tribal_alliance") + node_rank("camp_kitchens")

func defender_scrap_multiplier() -> float:
	return 2.0 if has("battle_tax") else 1.0

func cooldown_multiplier() -> float:
	return maxf(0.35, 1.0 - 0.15 * node_rank("cunning") - 0.05 * node_rank("quick_commands"))

func banner_duration_bonus() -> float:
	return 2.0 if has("tall_banner") else 0.0

func banner_radius_multiplier() -> float:
	return 1.15 if has("tall_banner") else 1.0

func call_horde_bonus() -> int:
	return 15 * node_rank("war_horn")

func warboss_duration_bonus() -> float:
	return 3.0 if has("warboss_roar") else 0.0

func is_cleared(map_index: int) -> bool:
	return cleared.has(map_index)

func medal_earned(medal_id: String) -> bool:
	return medals.has(medal_id)

func trophy_name(map_index: int) -> String:
	return TROPHY_NAMES[clampi(map_index, 0, TROPHY_NAMES.size() - 1)]

func challenges_for(map_index: int) -> Array:
	return CHALLENGES.get(map_index, [])

func _challenge_met(challenge: Dictionary, stats: Dictionary) -> bool:
	match str(challenge.kind):
		"time":
			return float(stats.get("time", INF)) <= float(challenge.value)
		"deploy":
			return int(stats.get("deployed", 999999)) <= int(challenge.value)
		"fallen":
			return int(stats.get("fallen", 999999)) < int(challenge.value)
	return false

func record_victory(map_index: int = -1, stats: Dictionary = {}) -> Dictionary:
	if map_index < 0:
		map_index = level
	map_index = clampi(map_index, 0, MAPS.size() - 1)
	var earned_medals: Array[String] = []
	var gained := 0
	if not is_cleared(map_index):
		cleared.append(map_index)
		if not debug_infinite_resources:
			trophies += 1
		gained += 1
	for challenge in challenges_for(map_index):
		var medal_id := str(challenge.id)
		if medal_earned(medal_id):
			continue
		if _challenge_met(challenge, stats):
			medals.append(medal_id)
			earned_medals.append(str(challenge.name))
			if not debug_infinite_resources:
				trophies += 1
			gained += 1
	unlocked_level = maxi(unlocked_level, mini(map_index + 1, MAPS.size() - 1))
	save_state()
	return {"trophies": gained, "medals": earned_medals}

func select_level(next: int) -> void:
	if next >= 0 and next <= unlocked_level:
		level = next
		save_state()

func selected_budget() -> int:
	if debug_infinite_resources:
		var frozen_budget := int(debug_resource_snapshot.get("selected_budget", reserve))
		return clampi(frozen_budget, 1, reserve)
	return reserve if deploy_count < 0 else clampi(deploy_count, 1, reserve)

func max_tank_orc_count(budget: int = -1) -> int:
	var points := selected_budget() if budget < 0 else maxi(0, budget)
	var cost := Units.reserve_cost(Units.TANK_ORC)
	return mini(MAX_TANK_ORC_CAP, floori(float(points) / float(maxi(1, cost))))

func selected_tank_orc_count(budget: int = -1) -> int:
	if not has("tank_orc"):
		return 0
	return mini(tank_orc_cap, max_tank_orc_count(budget))

func max_sapper_count(budget: int = -1) -> int:
	var points := selected_budget() if budget < 0 else maxi(0, budget)
	var tank_cost := Units.reserve_cost(Units.TANK_ORC)
	var sapper_cost := Units.reserve_cost(Units.SAPPER)
	var remaining := maxi(0, points - selected_tank_orc_count(points) * tank_cost)
	return mini(MAX_SAPPER_CAP, floori(float(remaining) / float(maxi(1, sapper_cost))))

func selected_sapper_count(budget: int = -1) -> int:
	if not has("sapper"):
		return 0
	return mini(sapper_cap, max_sapper_count(budget))

func max_goblin_archer_count(budget: int = -1) -> int:
	var points := selected_budget() if budget < 0 else maxi(0, budget)
	var remaining := points
	remaining -= selected_tank_orc_count(points) * Units.reserve_cost(Units.TANK_ORC)
	remaining -= selected_sapper_count(points) * Units.reserve_cost(Units.SAPPER)
	return mini(MAX_GOBLIN_ARCHER_CAP, floori(float(maxi(0, remaining)) / float(maxi(1, Units.reserve_cost(Units.GOBLIN_ARCHER)))))

func selected_goblin_archer_count(budget: int = -1) -> int:
	if not has("goblin_archer"):
		return 0
	return mini(goblin_archer_cap, max_goblin_archer_count(budget))

func selected_specialist_counts(budget: int = -1) -> Dictionary:
	var points := selected_budget() if budget < 0 else maxi(0, budget)
	# Allocate expensive front-line units first, then Sappers, then ranged Archers.
	return {
		Units.TANK_ORC: selected_tank_orc_count(points),
		Units.SAPPER: selected_sapper_count(points),
		Units.GOBLIN_ARCHER: selected_goblin_archer_count(points),
	}

func selected_goblin_count(budget: int = -1) -> int:
	var points := selected_budget() if budget < 0 else maxi(0, budget)
	var remaining := points
	var specialists := selected_specialist_counts(points)
	for unit_key in specialists:
		remaining -= int(specialists[unit_key]) * Units.reserve_cost(int(unit_key))
	var goblin_cost := Units.reserve_cost(Units.GOBLIN)
	return floori(float(maxi(0, remaining)) / float(maxi(1, goblin_cost)))

func selected_composition(budget: int = -1) -> Dictionary:
	var points := selected_budget() if budget < 0 else maxi(0, budget)
	var result := selected_specialist_counts(points)
	result[Units.GOBLIN] = selected_goblin_count(points)
	return result

func selected_unit_count(budget: int = -1) -> int:
	var total := 0
	for amount in selected_composition(budget).values():
		total += int(amount)
	return total

# Backwards-compatible helper: this now reports the number of deployed units,
# not the amount of Reserve committed to the raid.
func selected_count() -> int:
	return selected_unit_count()

func set_deploy_budget(value: int) -> bool:
	var next := clampi(value, 1, reserve)
	var stored := -1 if next >= reserve else next
	if deploy_count == stored and (not debug_infinite_resources or int(debug_resource_snapshot.get("selected_budget", next)) == next):
		return false
	deploy_count = stored
	if debug_infinite_resources:
		debug_resource_snapshot["selected_budget"] = next
	save_state()
	return true

func set_tank_orc_cap(value: int) -> bool:
	if not has("tank_orc"):
		return false
	# Store the preferred roster cap independently from the currently selected
	# raid budget. Effective deployment is clipped when composition is built.
	var next := clampi(value, 0, MAX_TANK_ORC_CAP)
	if next == tank_orc_cap:
		return false
	tank_orc_cap = next
	save_state()
	return true

func set_sapper_cap(value: int) -> bool:
	if not has("sapper"):
		return false
	# Keep Sapper preferences global across maps and budget changes, even if the
	# current budget temporarily leaves no Reserve available for them.
	var next := clampi(value, 0, MAX_SAPPER_CAP)
	if next == sapper_cap:
		return false
	sapper_cap = next
	save_state()
	return true

func set_goblin_archer_cap(value: int) -> bool:
	if not has("goblin_archer"):
		return false
	var next := clampi(value, 0, MAX_GOBLIN_ARCHER_CAP)
	if next == goblin_archer_cap:
		return false
	goblin_archer_cap = next
	save_state()
	return true
