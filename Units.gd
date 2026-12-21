extends RefCounted

## Stable numeric IDs stored in Swarm's packed unit-type array.
const GOBLIN := 0
const TANK_ORC := 1
const SAPPER := 2
const GOBLIN_ARCHER := 3

const VISUAL_GOBLIN := 0
const VISUAL_TANK_ORC := 1
const VISUAL_SAPPER := 2
const VISUAL_GOBLIN_ARCHER := 3

## Trait flags describe shared simulation behavior and specialist-specific properties.
const TRAIT_NONE := 0
const TRAIT_IGNORE_BANNER := 1 << 0
const TRAIT_EXPLODES_ON_DEATH := 1 << 1
const TRAIT_SEEKS_DEFENDERS := 1 << 2
const TRAIT_TAUNTS_DEFENDERS := 1 << 3
const TRAIT_ARMORED := 1 << 4
const TRAIT_RANGED_SIEGE := 1 << 5
const TRAIT_ENGAGES_HUMANS := 1 << 6
const TRAIT_ENGAGES_WARDENS := 1 << 7

## Unit definitions are authored here, then resolved once at spawn time.
## Runtime simulation reads cached values from Swarm's packed arrays, not this table.
const DEFINITIONS := {
	GOBLIN: {
		"id": GOBLIN,
		"key": "goblin",
		"name": "Goblin",
		"reserve_cost": 1,
		"texture_path": "res://goblin.png",
		"max_health": 1.0,
		"gate_damage": 1.0,
		"combat_damage": 1.0,
		"move_speed_min": 88.0,
		"move_speed_max": 110.0,
		"collision_radius": 5.5,
		"aggro_weight": 1.0,
		"traits": TRAIT_NONE,
		"visual_id": VISUAL_GOBLIN,
		"visual_scale": 1.0,
		"unlock_id": "",
	},
	TANK_ORC: {
		"id": TANK_ORC,
		"key": "tank_orc",
		"name": "Tank Orc",
		"reserve_cost": 20,
		"texture_path": "res://tank_orc.png",
		"max_health": 18.0,
		"gate_damage": 1.0,
		"combat_damage": 1.0,
		"move_speed_min": 72.0,
		"move_speed_max": 86.0,
		"collision_radius": 8.0,
		"aggro_weight": 12.0,
		"traits": TRAIT_TAUNTS_DEFENDERS | TRAIT_ARMORED | TRAIT_ENGAGES_HUMANS | TRAIT_ENGAGES_WARDENS,
		"visual_id": VISUAL_TANK_ORC,
		"visual_scale": 1.50,
		"unlock_id": "tank_orc",
	},
	SAPPER: {
		"id": SAPPER,
		"key": "sapper",
		"name": "Sapper",
		"reserve_cost": 8,
		"texture_path": "res://goblin.png",
		"max_health": 4.0,
		"gate_damage": 3.0,
		"combat_damage": 0.0,
		"move_speed_min": 78.0,
		"move_speed_max": 90.0,
		"collision_radius": 5.5,
		"aggro_weight": 0.35,
		"traits": TRAIT_IGNORE_BANNER | TRAIT_EXPLODES_ON_DEATH | TRAIT_SEEKS_DEFENDERS | TRAIT_ARMORED,
		"visual_id": VISUAL_SAPPER,
		"visual_scale": 1.08,
		"unlock_id": "sapper",
	},
	GOBLIN_ARCHER: {
		"id": GOBLIN_ARCHER,
		"key": "goblin_archer",
		"name": "Goblin Archer",
		"reserve_cost": 12,
		"texture_path": "res://goblin_archer.png",
		"max_health": 2.0,
		"gate_damage": 0.0,
		"combat_damage": 0.5,
		"move_speed_min": 82.0,
		"move_speed_max": 96.0,
		"collision_radius": 5.5,
		"aggro_weight": 0.65,
		"traits": TRAIT_RANGED_SIEGE | TRAIT_ENGAGES_HUMANS,
		"visual_id": VISUAL_GOBLIN_ARCHER,
		"visual_scale": 1.12,
		"unlock_id": "goblin_archer",
	},
}

static func get_definition(unit_id: int) -> Dictionary:
	# Treat this shared definition as read-only; runtime state belongs in Swarm's arrays.
	return DEFINITIONS.get(unit_id, {})

static func has_definition(unit_id: int) -> bool:
	return DEFINITIONS.has(unit_id)

static func reserve_cost(unit_id: int) -> int:
	var definition := get_definition(unit_id)
	return maxi(1, int(definition.get("reserve_cost", 1))) if not definition.is_empty() else 0

static func all_ids() -> Array[int]:
	var result: Array[int] = []
	for unit_id in DEFINITIONS:
		result.append(int(unit_id))
	result.sort()
	return result

static func max_collision_radius() -> float:
	var maximum := 1.0
	for unit_id in DEFINITIONS:
		var definition: Dictionary = DEFINITIONS[unit_id]
		maximum = maxf(maximum, float(definition.get("collision_radius", 5.5)))
	return maximum

static func can_engage_humans(unit_id: int) -> bool:
	var definition: Dictionary = get_definition(unit_id)
	return (int(definition.get("traits", TRAIT_NONE)) & TRAIT_ENGAGES_HUMANS) != 0

static func can_engage_wardens(unit_id: int) -> bool:
	var definition: Dictionary = get_definition(unit_id)
	return (int(definition.get("traits", TRAIT_NONE)) & TRAIT_ENGAGES_WARDENS) != 0
