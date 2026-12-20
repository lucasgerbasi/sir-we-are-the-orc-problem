extends RefCounted

const BANNER := "rally_banner"
const ROCK_LOBBER := "rock_lobber"
const WARBOSS := "warboss"
const CALL_HORDE := "call_horde"
const SLOT_COUNT := 3
const BANNER_RADIUS := 190.0
const ROCK_RADIUS := 74.0
const ROCK_DAMAGE := 3.0
const ROCK_STUN := 1.4
const WARBOSS_RADIUS := 150.0
const CALL_HORDE_AMOUNT := 30
const GATE_EXCLUSION := 420.0

const DEFINITIONS := {
	BANNER: {
		"name": "GATHER UP!!",
		"key": "1",
		"desc": "Plant a banner. Goblins inside its ring route to the banner along the roads, then keep pushing forward past it.",
		"cooldown": 8.0,
		"duration": 5.0,
		"targeting": "ground",
		"icon": "banner",
		"color": Color("e6ad57"),
		"unlock": "",
	},
	ROCK_LOBBER: {
		"name": "HEAVY LOBBA",
		"key": "2",
		"desc": "Hurl a boulder at a point. Defenders caught in the blast take 3 damage and are stunned for 1.4 seconds.",
		"cooldown": 6.0,
		"duration": 0.0,
		"targeting": "ground",
		"icon": "rock",
		"color": Color("c9a26b"),
		"unlock": ROCK_LOBBER,
	},
	WARBOSS: {
		"name": "WAAAAAGH!",
		"key": "3",
		"desc": "Summon a Warboss near your goblins. He advances slowly, smashes defenders, and nearby goblins swirl around him.",
		"cooldown": 45.0,
		"duration": 14.0,
		"targeting": "ground",
		"icon": "warboss",
		"color": Color("e8793f"),
		"unlock": WARBOSS,
	},
	CALL_HORDE: {
		"name": "BLOW DA HORN!",
		"key": "4",
		"desc": "Once per raid, call a pack of 30 goblins to a chosen point.",
		"cooldown": 60.0,
		"duration": 0.0,
		"targeting": "ground",
		"icon": "horde",
		"color": Color("8ebc72"),
		"unlock": CALL_HORDE,
		"once": true,
	},
}

static func get_def(id: String) -> Dictionary:
	return DEFINITIONS.get(id, {})

static func default_loadout() -> Array[String]:
	var result: Array[String] = []
	for i in range(SLOT_COUNT):
		result.append(BANNER if i == 0 else "")
	return result
