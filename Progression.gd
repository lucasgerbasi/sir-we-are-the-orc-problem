extends RefCounted

const PATH := "user://raid_progress.cfg"
const TREE_SIZE := Vector2(1600, 900)
const MAPS := ["res://maps/Outpost.tscn", "res://maps/BriarPass.tscn", "res://maps/Citadel.tscn"]
const NAMES := ["Muddy Turnip Outpost", "Briar Pass", "Royal Citadel"]
const GATE_HP := [12, 16, 40]
const BRANCH_COLORS := {
	"root": Color("c8d98a"),
	"amber": Color("e6a54b"),
	"green": Color("7fbf6a"),
	"orange": Color("e8793f"),
	"yellow": Color("efd25a"),
	"cyan": Color("5fb8e0"),
	"purple": Color("a888e8"),
}
# Node tree data. kind: "major", "minor" or "notable".
# pos is in the 1600 x 900 tree space. A node needs its "requires" parent at
# rank 1 before it can be bought. Each rank costs cost * (next rank).
const NODES := {
	# Amber branch: speed
	"quick_feet": {"name": "Quick Feet", "kind": "major", "branch": "amber", "pos": Vector2(470, 290), "requires": "", "cost": 10, "max": 1, "glyph": "boot", "desc": "All goblins move 15% faster."},
	"loose_stride": {"name": "Loose Stride", "kind": "minor", "branch": "amber", "pos": Vector2(330, 225), "requires": "quick_feet", "cost": 4, "max": 3, "glyph": "", "desc": "All goblins move 3% faster per rank."},
	"wind_step": {"name": "Wind Step", "kind": "minor", "branch": "amber", "pos": Vector2(300, 345), "requires": "loose_stride", "cost": 5, "max": 2, "glyph": "", "desc": "All goblins move 2% faster per rank."},
	"dusk_raid": {"name": "Dusk Raid", "kind": "notable", "branch": "amber", "pos": Vector2(440, 150), "requires": "quick_feet", "cost": 18, "max": 1, "glyph": "moon", "desc": "Enemy towers have 15% less range."},
	# Green branch: health
	"tough_hide": {"name": "Tough Hide", "kind": "major", "branch": "green", "pos": Vector2(520, 650), "requires": "", "cost": 15, "max": 1, "glyph": "hide", "desc": "All goblins gain +1 health."},
	"thick_skin": {"name": "Thick Skin", "kind": "minor", "branch": "green", "pos": Vector2(380, 610), "requires": "tough_hide", "cost": 9, "max": 2, "glyph": "", "desc": "All goblins gain +1 health per rank."},
	"iron_guts": {"name": "Iron Guts", "kind": "minor", "branch": "green", "pos": Vector2(390, 730), "requires": "thick_skin", "cost": 12, "max": 1, "glyph": "", "desc": "All goblins gain +1 health."},
	"burly": {"name": "Burly", "kind": "notable", "branch": "green", "pos": Vector2(580, 790), "requires": "tough_hide", "cost": 24, "max": 1, "glyph": "heart", "desc": "All goblins gain +2 health."},
	# Orange branch: runners
	"runner_breeding": {"name": "Runner Breeding", "kind": "major", "branch": "orange", "pos": Vector2(760, 170), "requires": "quick_feet", "cost": 15, "max": 1, "glyph": "runner", "desc": "Unlock runners. They move 35% faster and have 2 base health."},
	"sprint_legs": {"name": "Sprint Legs", "kind": "minor", "branch": "orange", "pos": Vector2(620, 120), "requires": "runner_breeding", "cost": 6, "max": 3, "glyph": "", "desc": "Runners move 8% faster per rank."},
	"long_stride": {"name": "Long Stride", "kind": "minor", "branch": "orange", "pos": Vector2(790, 70), "requires": "runner_breeding", "cost": 8, "max": 2, "glyph": "", "desc": "Runners gain +1 health per rank."},
	"bloodhounds": {"name": "Bloodhounds", "kind": "notable", "branch": "orange", "pos": Vector2(900, 190), "requires": "sprint_legs", "cost": 20, "max": 1, "glyph": "claw", "desc": "Runners gain +10% speed and +1 health."},
	# Yellow branch: scrap
	"scavengers": {"name": "Scavengers", "kind": "major", "branch": "yellow", "pos": Vector2(1140, 180), "requires": "quick_feet", "cost": 20, "max": 1, "glyph": "coin", "desc": "Earn 25% extra Scrap at the end of each raid."},
	"greedy_hands": {"name": "Greedy Hands", "kind": "minor", "branch": "yellow", "pos": Vector2(1270, 120), "requires": "scavengers", "cost": 6, "max": 3, "glyph": "", "desc": "Earn +5% Scrap per rank."},
	"gold_nose": {"name": "Gold Nose", "kind": "notable", "branch": "yellow", "pos": Vector2(1310, 250), "requires": "greedy_hands", "cost": 14, "max": 1, "glyph": "coin", "desc": "Earn +10% extra Scrap."},
	"cheap_recruits": {"name": "Cheap Recruits", "kind": "minor", "branch": "yellow", "pos": Vector2(1110, 70), "requires": "scavengers", "cost": 10, "max": 1, "glyph": "", "desc": "Recruiting a goblin costs 1 less Scrap."},
	# Cyan branch: shields
	"shield_breeding": {"name": "Shield Breeding", "kind": "major", "branch": "cyan", "pos": Vector2(870, 690), "requires": "tough_hide", "cost": 22, "max": 1, "glyph": "shield", "desc": "Unlock shield goblins. They move 20% slower and have 4 base health."},
	"iron_plating": {"name": "Iron Plating", "kind": "minor", "branch": "cyan", "pos": Vector2(720, 760), "requires": "shield_breeding", "cost": 8, "max": 2, "glyph": "", "desc": "Shields gain +1 health per rank."},
	"tower_shields": {"name": "Tower Shields", "kind": "minor", "branch": "cyan", "pos": Vector2(1040, 770), "requires": "shield_breeding", "cost": 6, "max": 2, "glyph": "", "desc": "Shields move 6% faster per rank."},
	"juggernaut": {"name": "Juggernaut", "kind": "notable", "branch": "cyan", "pos": Vector2(900, 815), "requires": "iron_plating", "cost": 22, "max": 1, "glyph": "shield", "desc": "Shields gain +1 health and move 4% faster."},
	# Purple branch: gate damage
	"strong_jaws": {"name": "Strong Jaws", "kind": "major", "branch": "purple", "pos": Vector2(1330, 480), "requires": "shield_breeding", "cost": 30, "max": 1, "glyph": "jaws", "desc": "Each goblin deals +1 damage to the gate."},
	"jagged_teeth": {"name": "Jagged Teeth", "kind": "minor", "branch": "purple", "pos": Vector2(1450, 390), "requires": "strong_jaws", "cost": 32, "max": 1, "glyph": "", "desc": "Each goblin deals +1 damage to the gate."},
	"blood_frenzy": {"name": "Blood Frenzy", "kind": "minor", "branch": "purple", "pos": Vector2(1470, 570), "requires": "strong_jaws", "cost": 6, "max": 3, "glyph": "", "desc": "All goblins move 3% faster per rank."},
	"warlord": {"name": "Warlord", "kind": "notable", "branch": "purple", "pos": Vector2(1320, 640), "requires": "jagged_teeth", "cost": 40, "max": 1, "glyph": "jaws", "desc": "Each goblin deals +1 damage to the gate."},
}

var bank := 0
var reserve := 20
var deploy_count := -1
var level := 0
var unlocked_level := 0
var ranks: Dictionary = {}
var skills: Array[String] = []
var runner_share := 0.0
var shield_share := 0.0
var enabled := true
var save_path := PATH

func load_state(should_save: bool = true) -> void:
	enabled = should_save
	bank = 0
	reserve = 20
	deploy_count = -1
	level = 0
	unlocked_level = 0
	ranks.clear()
	skills.clear()
	runner_share = 0.0
	shield_share = 0.0
	if not enabled:
		return
	var config := ConfigFile.new()
	if config.load(save_path) != OK:
		return
	bank = maxi(0, int(config.get_value("raid", "scrap", 0)))
	reserve = clampi(int(config.get_value("raid", "reserve", 20)), 20, 4000)
	level = clampi(int(config.get_value("campaign", "level", 0)), 0, MAPS.size() - 1)
	unlocked_level = clampi(int(config.get_value("campaign", "unlocked", 0)), level, MAPS.size() - 1)
	var saved_ranks = config.get_value("campaign", "ranks", {})
	if saved_ranks is Dictionary:
		for id in saved_ranks:
			_set_rank(str(id), int(saved_ranks[id]))
	# Old saves only stored owned nodes in a flat list.
	for skill in config.get_value("campaign", "skills", []):
		if not ranks.has(str(skill)):
			_set_rank(str(skill), 1)
	runner_share = clampf(float(config.get_value("campaign", "runner_share", 0.0)), 0, 1) if has("runner_breeding") else 0.0
	shield_share = clampf(float(config.get_value("campaign", "shield_share", 0.0)), 0, 1 - runner_share) if has("shield_breeding") else 0.0
	deploy_count = clampi(int(config.get_value("campaign", "deploy_count", -1)), -1, reserve)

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
	config.set_value("raid", "scrap", bank)
	config.set_value("raid", "reserve", reserve)
	config.set_value("campaign", "level", level)
	config.set_value("campaign", "unlocked", unlocked_level)
	config.set_value("campaign", "ranks", ranks)
	config.set_value("campaign", "skills", skills)
	config.set_value("campaign", "runner_share", runner_share)
	config.set_value("campaign", "shield_share", shield_share)
	config.set_value("campaign", "deploy_count", deploy_count)
	if config.save(save_path) != OK:
		push_warning("Could not save campaign progress.")

func node_rank(id: String) -> int:
	return int(ranks.get(id, 0))

func has(id: String) -> bool:
	return node_rank(id) > 0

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
	return prerequisite_met(id) and bank >= node_cost(id)

func buy_node(id: String) -> bool:
	if not can_buy_node(id):
		return false
	bank -= node_cost(id)
	_set_rank(id, node_rank(id) + 1)
	save_state()
	return true

func respec() -> void:
	for id in ranks.keys():
		var r := int(ranks[id])
		bank += int(NODES[id].cost) * r * (r + 1) / 2
	ranks.clear()
	skills.clear()
	runner_share = 0
	shield_share = 0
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
	if bank >= cost and reserve < 4000:
		bank -= cost
		reserve = mini(4000, reserve + 5)
		save_state()
		return true
	return false

func recruit_cost() -> int:
	return maxi(1, 5 - node_rank("cheap_recruits"))

func record_victory() -> void:
	unlocked_level = maxi(unlocked_level, mini(level + 1, MAPS.size() - 1))
	save_state()

func select_level(next: int) -> void:
	if next >= 0 and next <= unlocked_level:
		level = next
		save_state()

func selected_count() -> int:
	return reserve if deploy_count < 0 else clampi(deploy_count, 1, reserve)

func speed_multiplier() -> float:
	return 1.0 + 0.15 * node_rank("quick_feet") + 0.03 * node_rank("loose_stride") + 0.02 * node_rank("wind_step") + 0.03 * node_rank("blood_frenzy")

func extra_health() -> int:
	return node_rank("tough_hide") + node_rank("thick_skin") + node_rank("iron_guts") + 2 * node_rank("burly")

func gate_bonus() -> int:
	return node_rank("strong_jaws") + node_rank("jagged_teeth") + node_rank("warlord")

func reward_multiplier() -> float:
	return 1.0 + 0.25 * node_rank("scavengers") + 0.05 * node_rank("greedy_hands") + 0.10 * node_rank("gold_nose")

func runner_speed() -> float:
	return 1.35 + 0.08 * node_rank("sprint_legs") + 0.10 * node_rank("bloodhounds")

func runner_health_bonus() -> int:
	return node_rank("long_stride") + node_rank("bloodhounds")

func shield_health() -> int:
	return 4 + node_rank("iron_plating") + node_rank("juggernaut")

func shield_speed() -> float:
	return 0.8 + 0.06 * node_rank("tower_shields") + 0.04 * node_rank("juggernaut")

func tower_range_multiplier() -> float:
	return 1.0 - 0.15 * node_rank("dusk_raid")
