extends RefCounted

## Kingdom troop definitions. Runtime combat state belongs to HumanArmy's packed arrays.
const LEVY := 0
const MEN_AT_ARMS := 1
const MAX_COLLISION_RADIUS := 7.0

const DEFINITIONS := {
	LEVY: {
		"id": LEVY,
		"key": "levy",
		"name": "Militia Levy",
		"max_health": 5.0,
		"move_speed": 56.0,
		"damage": 1.0,
		"attack_interval": 0.95,
		"attack_range": 22.0,
		"aggro_range": 142.0,
		"collision_radius": 5.0,
		"visual_scale": 0.68,
		"tint": Color(0.91, 0.76, 0.53, 1.0),
	},
	MEN_AT_ARMS: {
		"id": MEN_AT_ARMS,
		"key": "men_at_arms",
		"name": "Men-at-Arms",
		"max_health": 13.0,
		"move_speed": 43.0,
		"damage": 2.0,
		"attack_interval": 0.78,
		"attack_range": 25.0,
		"aggro_range": 178.0,
		"collision_radius": 7.0,
		# Matches the Levy's on-screen size. The blue tint still separates the
		# two troop types at a glance; before this they rendered ~50% larger
		# than the yellow levy and read as oversized against the horde.
		"visual_scale": 0.68,
		"tint": Color(0.63, 0.75, 0.91, 1.0),
	},
}

static func get_definition(unit_id: int) -> Dictionary:
	return DEFINITIONS.get(unit_id, {})
