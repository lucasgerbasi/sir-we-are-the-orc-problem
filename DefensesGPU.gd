extends Node2D

const Nav = preload("res://NavigationField.gd")
const SwarmType = preload("res://SwarmGPU.gd")
const Marker = preload("res://DefenseMarker.gd")

const ARROW_SPEED := 560.0
const ARROW_LIFE := 1.6
const ARROW_HIT_RADIUS := 10.0
const ARROW_TRACK_RADIUS := 34.0

const WARDEN_BLOCK_RADIUS := 16.0
const WARDEN_ENGAGE_RADIUS := 110.0
const WARDEN_SWING_ARC := 1.35

const SOLDIER_BLOCK_RADIUS := 9.0
const SOLDIER_CONTACT_RADIUS := 24.0
const SOLDIER_MELEE_REACH := 24.0
const SOLDIER_SWING_ARC := 1.15
const SOLDIER_MAX_TARGETS := 3
const SOLDIER_SPEED := 76.0
const SOLDIER_SCAN_INTERVAL := 0.15
const SOLDIER_SLOT_OFFSETS := [
	Vector2(0, -22),
	Vector2(0, 22),
	Vector2(-22, 0),
	Vector2(22, -16),
	Vector2(22, 16),
	Vector2(-22, 22),
]

const CONTACT_INTERVAL := 0.6
const CONTACT_MAX_HITS := 2
const SOLDIER_MAX_ATTACKERS := 1
const TOWER_HEALTH := 12.0
const WARBOSS_CLEAVE_INTERVAL := 0.72
const WARBOSS_CLEAVE_RADIUS := 68.0
const WARBOSS_CLEAVE_DAMAGE := 4.0
const WARBOSS_WARDEN_DPS := 3.0
const WARBOSS_SOLDIER_DPS := 1.5
const WARBOSS_TOWER_DPS := 1.2
const ROCK_IMPACT_FX_TIME := 0.55
const GOBLIN_ARCHER_ARROW_SPEED := 460.0
const GOBLIN_ARCHER_ARROW_LIFETIME := 2.0
const GOBLIN_ARCHER_ARROW_HIT_RADIUS := 20.0
const SAPPER_MAX_TARGET_DISTANCE := 2700.0
const SAPPER_APPROACH_PADDING := 7.0
const SAPPER_APPROACH_RADIUS := 5.5

@export_group("Custom Sprites")
@export var archer_tower_texture: Texture2D
@export var knight_tower_texture: Texture2D
@export var warden_south_texture: Texture2D
@export var warden_north_texture: Texture2D
@export var warden_east_texture: Texture2D
@export var warden_west_texture: Texture2D
@export var knight_south_texture: Texture2D
@export var knight_north_texture: Texture2D
@export var knight_east_texture: Texture2D
@export var knight_west_texture: Texture2D

signal defender_fallen(points: PackedVector2Array)
signal defenders_damaged(amount: float, where: Vector2)

@onready var navigation: Nav = $"../NavigationField"
@onready var swarm: SwarmType = $"../Swarm"
@onready var fx: Node2D = $FX

var towers: Array[Dictionary] = []
var wardens: Array[Dictionary] = []
var barracks: Array[Dictionary] = []
var soldiers: Array[Dictionary] = []
var arrows: Array[Dictionary] = []
var goblin_arrows: Array[Dictionary] = []
var archer_wall_regions: Array = []
var impacts: Array[Dictionary] = []
var human_army: Node2D = null
var telegraph_manager: Node = null

var running := false
var sim_ms := 0.0
var range_multiplier := 1.0
var tower_kills := 0
var knight_kills := 0
var tower_shots := 0
var warboss_swing_timer := 0.0
var warboss_slash := 0.0
var warboss_slash_aim := Vector2.RIGHT

func _ready() -> void:
	# Draw defenders below the Swarm (z 0) so goblins are always on top.
	# HumanArmy also uses z_index -1 for the same reason.
	z_index = 0
	swarm.killed.connect(func(n: int): tower_kills += n)
	_load_custom_textures()
	# Wall contours are static during a raid. Cache their layout-space polygons
	# once instead of rebuilding region arrays for every Archer target scan.
	if navigation != null and navigation.layout != null:
		archer_wall_regions = navigation.layout.regions("Walls")

func set_human_army(army: Node2D) -> void:
	human_army = army

func set_telegraph_manager(manager: Node) -> void:
	telegraph_manager = manager

## Stable source IDs are shared by the CPU and GPU defense implementations.
func get_telegraph_source_key(kind: String, index: int) -> String:
	match kind.to_lower():
		"tower":
			return str(towers[index].get("source_key", "")) if index >= 0 and index < towers.size() else ""
		"warden":
			return str(wardens[index].get("source_key", "")) if index >= 0 and index < wardens.size() else ""
		"soldier":
			return str(soldiers[index].get("source_key", "")) if index >= 0 and index < soldiers.size() else ""
	return ""

func _interrupt_telegraph_source(defender: Dictionary, reason: String) -> void:
	if telegraph_manager == null or not is_instance_valid(telegraph_manager):
		return
	var source_key := str(defender.get("source_key", ""))
	if source_key.is_empty() or not telegraph_manager.has_method("interrupt_source"):
		return
	telegraph_manager.call("interrupt_source", source_key, reason)

## Return the nearest living Archer Tower as a telegraph-capable caster.
## `from_global` is usually the player's selected spell target.
func nearest_tower_source(from_global: Vector2, max_range: float = INF) -> Dictionary:
	var best_index := -1
	var best_world := Vector2.INF
	var safe_range: float = maxf(0.0, max_range)
	var best_distance_sq: float = safe_range * safe_range
	for index in range(towers.size()):
		var tower: Dictionary = towers[index]
		if not bool(tower.get("alive", false)) or float(tower.get("stun", 0.0)) > 0.0:
			continue
		var tower_position: Vector2 = tower.get("pos", Vector2.ZERO)
		var tower_world: Vector2 = to_global(tower_position)
		var distance_sq := from_global.distance_squared_to(tower_world)
		if distance_sq <= best_distance_sq:
			best_distance_sq = distance_sq
			best_index = index
			best_world = tower_world
	if best_index < 0:
		return {}
	return {
		"index": best_index,
		"source_key": get_telegraph_source_key("tower", best_index),
		"display_name": "ARCHER TOWER %d" % (best_index + 1),
		"world_position": best_world,
	}

func _find_texture(names: Array[String]) -> Texture2D:
	for base in names:
		for folder in ["res://", "res://sprites/", "res://assets/"]:
			var path: String = folder + base
			if ResourceLoader.exists(path):
				var res := ResourceLoader.load(path)
				if res is Texture2D:
					return res as Texture2D
	return null

func _load_custom_textures() -> void:
	if archer_tower_texture == null:
		archer_tower_texture = _find_texture(["archer_tower.png"])
	if knight_tower_texture == null:
		knight_tower_texture = _find_texture(["knight_tower.png", "barracks.png"])
	if warden_south_texture == null:
		warden_south_texture = _find_texture(["warden.png", "warden_south.png"])
	if warden_north_texture == null:
		warden_north_texture = _find_texture(["warden_north.png"])
	if warden_east_texture == null:
		warden_east_texture = _find_texture(["warden_east.png"])
	if warden_west_texture == null:
		warden_west_texture = _find_texture(["warden_west.png"])
	if knight_south_texture == null:
		knight_south_texture = _find_texture(["knight.png", "knight_south.png"])
	if knight_north_texture == null:
		knight_north_texture = _find_texture(["knight_north.png"])
	if knight_east_texture == null:
		knight_east_texture = _find_texture(["knight_east.png"])
	if knight_west_texture == null:
		knight_west_texture = _find_texture(["knight_west.png"])
	var all_tex := [
		archer_tower_texture, knight_tower_texture,
		warden_south_texture, warden_north_texture, warden_east_texture, warden_west_texture,
		knight_south_texture, knight_north_texture, knight_east_texture, knight_west_texture,
	]
	for tex in all_tex:
		if tex != null and tex.get_width() <= 64 and tex.get_height() <= 64:
			texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			break

func configure(markers: Array) -> void:
	towers.clear()
	wardens.clear()
	barracks.clear()
	soldiers.clear()
	arrows.clear()
	goblin_arrows.clear()
	for marker in markers:
		var local_pos := to_local(marker.global_position)
		if marker.kind == Marker.Kind.WARDEN:
			wardens.append({
				"source_key": "warden:%d" % wardens.size(),
				"pos": to_local(navigation.relocate(marker.global_position)),
				"reach": marker.radius,
				"interval": maxf(0.2, marker.interval),
				"delay": marker.start_delay,
				"damage": maxi(1, marker.damage),
				"one_shot": marker.one_shot,
				"aim": Vector2.LEFT,
				"health_max": marker.health,
				"health": marker.health,
				"alive": true,
				"blocker_id": -1,
				"time": 0.0,
				"contact": 0.0,
				"swing": 0.0,
				"flash": 0.0,
				"stun": 0.0,
			})
		elif marker.kind == Marker.Kind.KNIGHT_TOWER:
			var rally := navigation.relocate(marker.global_position)
			var tower_idx := barracks.size()
			var count: int = clampi(marker.squad_size, 1, 6)
			barracks.append({
				"pos": local_pos,
				"rally": to_local(rally),
				"aggro_radius": marker.radius,
				"respawn_time": maxf(1.0, marker.respawn_time),
			})
			for s in range(count):
				var offset: Vector2 = SOLDIER_SLOT_OFFSETS[s % SOLDIER_SLOT_OFFSETS.size()]
				var slot := to_local(navigation.relocate(rally + offset))
				soldiers.append({
					"source_key": "soldier:%d" % soldiers.size(),
					"tower": tower_idx,
					"home": to_local(rally),
					"slot": slot,
					"pos": slot,
					"aggro_radius": marker.radius,
					"interval": maxf(0.25, marker.interval),
					"delay": marker.start_delay + float(s) * 0.15,
					"damage": maxi(1, marker.damage),
					"respawn_time": maxf(1.0, marker.respawn_time),
					"respawn_timer": 0.0,
					"health_max": marker.soldier_health,
					"health": marker.soldier_health,
					"alive": true,
					"blocker_id": -1,
					"aim": Vector2.LEFT,
					"time": 0.0,
					"contact": 0.0,
					"swing": 0.0,
					"flash": 0.0,
					"stun": 0.0,
					"scan_timer": float(s) * 0.05,
					"cached_target": Vector2.INF,
				})
		else:
			towers.append({
				"source_key": "tower:%d" % towers.size(),
				"pos": local_pos,
				"radius": marker.radius,
				"interval": maxf(0.2, marker.interval),
				"delay": marker.start_delay,
				"damage": maxi(1, marker.damage),
				"one_shot": marker.one_shot,
				"time": 0.0,
				"shots": 0,
				"recoil": 0.0,
				"aim": Vector2.RIGHT,
				"health_max": TOWER_HEALTH,
				"health": TOWER_HEALTH,
				"alive": true,
				"stun": 0.0,
			})
	queue_redraw()


func barrack_spawn_points_world() -> Array[Vector2]:
	var points: Array[Vector2] = []
	for barrack in barracks:
		points.append(to_global(barrack.rally))
	return points

func start_raid(range_scale: float = 1.0) -> void:
	range_multiplier = range_scale
	running = true
	tower_kills = 0
	knight_kills = 0
	tower_shots = 0
	warboss_swing_timer = 0.0
	warboss_slash = 0.0
	arrows.clear()
	goblin_arrows.clear()
	impacts.clear()
	navigation.clear_blockers()
	for tower in towers:
		tower.alive = true
		tower.health = tower.health_max
		tower.stun = 0.0
		tower.time = float(tower.interval) - float(tower.delay)
		tower.recoil = 0.0
	for warden in wardens:
		warden.alive = true
		warden.health = warden.health_max
		warden.stun = 0.0
		warden.time = float(warden.interval) - float(warden.delay)
		warden.contact = 0.0
		warden.swing = 0.0
		warden.flash = 0.0
		warden.aim = Vector2.LEFT
		warden.blocker_id = navigation.add_blocker(to_global(warden.pos), WARDEN_BLOCK_RADIUS, WARDEN_ENGAGE_RADIUS)
	for soldier in soldiers:
		soldier.alive = true
		soldier.health = soldier.health_max
		soldier.stun = 0.0
		soldier.pos = soldier.slot
		soldier.respawn_timer = 0.0
		soldier.time = float(soldier.interval) - float(soldier.delay)
		soldier.contact = 0.0
		soldier.swing = 0.0
		soldier.flash = 0.0
		soldier.aim = Vector2.LEFT
		soldier.scan_timer = 0.0
		soldier.cached_target = Vector2.INF
		# Soldiers remain physical blockers, but do not attract the regular horde.
		soldier.blocker_id = navigation.add_blocker(to_global(soldier.pos), SOLDIER_BLOCK_RADIUS, 0.0)
	queue_redraw()

func stop_raid() -> void:
	running = false
	warboss_swing_timer = 0.0
	warboss_slash = 0.0
	arrows.clear()
	goblin_arrows.clear()
	impacts.clear()
	navigation.clear_blockers()
	for tower in towers:
		tower.alive = true
		tower.health = tower.health_max
		tower.stun = 0.0
		tower.recoil = 0.0
	for warden in wardens:
		warden.alive = true
		warden.health = warden.health_max
		warden.stun = 0.0
		warden.blocker_id = -1
		warden.swing = 0.0
		warden.flash = 0.0
		warden.aim = Vector2.LEFT
	for soldier in soldiers:
		soldier.alive = true
		soldier.health = soldier.health_max
		soldier.stun = 0.0
		soldier.pos = soldier.slot
		soldier.blocker_id = -1
		soldier.respawn_timer = 0.0
		soldier.swing = 0.0
		soldier.flash = 0.0
		soldier.cached_target = Vector2.INF
	queue_redraw()

func _physics_process(delta: float) -> void:
	var start_usec := Time.get_ticks_usec()
	for tower in towers:
		tower.recoil = maxf(0.0, float(tower.recoil) - delta)
		tower.stun = maxf(0.0, float(tower.stun) - delta)
	for warden in wardens:
		warden.swing = maxf(0.0, float(warden.swing) - delta)
		warden.flash = maxf(0.0, float(warden.flash) - delta)
		warden.stun = maxf(0.0, float(warden.stun) - delta)
	for soldier in soldiers:
		soldier.swing = maxf(0.0, float(soldier.swing) - delta)
		soldier.flash = maxf(0.0, float(soldier.flash) - delta)
		soldier.stun = maxf(0.0, float(soldier.stun) - delta)
	warboss_slash = maxf(0.0, warboss_slash - delta)
	var i := impacts.size() - 1
	while i >= 0:
		impacts[i].life = float(impacts[i].life) - delta
		if float(impacts[i].life) <= 0.0:
			impacts.remove_at(i)
		i -= 1
	if not running:
		return
	_update_warboss(delta)
	_update_towers(delta)
	_update_arrows(delta)
	_update_wardens(delta)
	_update_soldiers(delta)
	if swarm != null:
		swarm.process_pending_sapper_explosions()
	sim_ms = lerpf(sim_ms, float(Time.get_ticks_usec() - start_usec) / 1000.0, 0.15)

func _hurt_tower(tower: Dictionary, amount: float, stun: float, fallen: PackedVector2Array) -> float:
	if not bool(tower.alive) or amount <= 0.0:
		return 0.0
	var before := float(tower.health)
	tower.health = maxf(0.0, before - amount)
	if stun > 0.0 and float(tower.health) > 0.0:
		_interrupt_telegraph_source(tower, "SOURCE INTERRUPTED")
		tower.stun = maxf(float(tower.stun), stun)
	if float(tower.health) <= 0.0:
		_interrupt_telegraph_source(tower, "SOURCE DESTROYED")
		tower.alive = false
		tower.stun = 0.0
		fallen.append(to_global(tower.pos))
	return minf(before, amount)

func _hurt_warden(warden: Dictionary, amount: float, stun: float, fallen: PackedVector2Array) -> float:
	if not bool(warden.alive) or amount <= 0.0:
		return 0.0
	var before := float(warden.health)
	warden.health = maxf(0.0, before - amount)
	warden.flash = 0.2
	if stun > 0.0 and float(warden.health) > 0.0:
		_interrupt_telegraph_source(warden, "SOURCE INTERRUPTED")
		warden.stun = maxf(float(warden.stun), stun)
	if float(warden.health) <= 0.0:
		_interrupt_telegraph_source(warden, "SOURCE DESTROYED")
		warden.alive = false
		warden.stun = 0.0
		if int(warden.blocker_id) >= 0:
			navigation.remove_blocker(int(warden.blocker_id))
			warden.blocker_id = -1
		fallen.append(to_global(warden.pos))
	return minf(before, amount)

func _hurt_soldier(soldier: Dictionary, amount: float, stun: float, fallen: PackedVector2Array) -> float:
	if not bool(soldier.alive) or amount <= 0.0:
		return 0.0
	var before := float(soldier.health)
	soldier.health = maxf(0.0, before - amount)
	soldier.flash = 0.2
	if stun > 0.0 and float(soldier.health) > 0.0:
		_interrupt_telegraph_source(soldier, "SOURCE INTERRUPTED")
		soldier.stun = maxf(float(soldier.stun), stun)
	if float(soldier.health) <= 0.0:
		_interrupt_telegraph_source(soldier, "SOURCE DESTROYED")
		soldier.alive = false
		soldier.stun = 0.0
		soldier.respawn_timer = float(soldier.respawn_time)
		if int(soldier.blocker_id) >= 0:
			navigation.remove_blocker(int(soldier.blocker_id))
			soldier.blocker_id = -1
		fallen.append(to_global(soldier.pos))
	return minf(before, amount)

## True if any living defender (tower, warden, or soldier) is within `radius`
## of the given world point. Used by SwarmGPU to decide when a goblin should
## stop and start chewing on whatever it bumped into.
func has_defender_near(point: Vector2, radius: float) -> bool:
	var local := to_local(point)
	for tower in towers:
		if bool(tower.alive) and local.distance_squared_to(tower.pos) <= (radius + 17.0) * (radius + 17.0):
			return true
	for warden in wardens:
		if bool(warden.alive) and local.distance_squared_to(warden.pos) <= (radius + 14.0) * (radius + 14.0):
			return true
	for soldier in soldiers:
		if bool(soldier.alive) and local.distance_squared_to(soldier.pos) <= (radius + 9.0) * (radius + 9.0):
			return true
	return false

## Apply specialist damage to one selected barracks soldier.
func damage_tower_target(tower: Dictionary, damage: float) -> float:
	if not running or damage <= 0.0 or not bool(tower.get("alive", false)):
		return 0.0
	var fallen := PackedVector2Array()
	var dealt: float = _hurt_tower(tower, damage, 0.0, fallen)
	if dealt > 0.0:
		defenders_damaged.emit(dealt, to_global(tower.pos))
	if not fallen.is_empty():
		defender_fallen.emit(fallen)
	return dealt

func damage_warden_target(warden: Dictionary, damage: float) -> float:
	if not running or damage <= 0.0 or not bool(warden.get("alive", false)):
		return 0.0
	var fallen := PackedVector2Array()
	var dealt: float = _hurt_warden(warden, damage, 0.0, fallen)
	if dealt > 0.0:
		defenders_damaged.emit(dealt, to_global(warden.pos))
	if not fallen.is_empty():
		defender_fallen.emit(fallen)
	return dealt

func damage_soldier_target(soldier: Dictionary, damage: float) -> float:
	if not running or damage <= 0.0 or not bool(soldier.get("alive", false)):
		return 0.0
	var fallen := PackedVector2Array()
	var dealt := _hurt_soldier(soldier, damage, 0.0, fallen)
	if dealt > 0.0:
		defenders_damaged.emit(dealt, to_global(soldier.pos))
	if not fallen.is_empty():
		defender_fallen.emit(fallen)
	return dealt

## Split damage across nearby live towers and Wardens. Soldier damage is
## optional because regular Goblins are not allowed to attack barracks troops.
func damage_defenders_near(point: Vector2, radius: float, damage: float, include_soldiers: bool = true) -> float:
	if not running or damage <= 0.0:
		return 0.0
	var local := to_local(point)
	var targets: Array = []
	for tower in towers:
		if bool(tower.alive) and local.distance_squared_to(tower.pos) <= (radius + 17.0) * (radius + 17.0):
			targets.append(["tower", tower])
	for warden in wardens:
		if bool(warden.alive) and local.distance_squared_to(warden.pos) <= (radius + 14.0) * (radius + 14.0):
			targets.append(["warden", warden])
	if include_soldiers:
		for soldier in soldiers:
			if bool(soldier.alive) and local.distance_squared_to(soldier.pos) <= (radius + 9.0) * (radius + 9.0):
				targets.append(["soldier", soldier])
	if targets.is_empty():
		return 0.0
	var per := damage / float(targets.size())
	var dealt := 0.0
	var fallen := PackedVector2Array()
	for t in targets:
		var kind: String = t[0]
		var d := 0.0
		if kind == "tower":
			d = _hurt_tower(t[1], per, 0.0, fallen)
		elif kind == "warden":
			d = _hurt_warden(t[1], per, 0.0, fallen)
		else:
			d = _hurt_soldier(t[1], per, 0.0, fallen)
		dealt += d
	if dealt > 0.0:
		defenders_damaged.emit(dealt, point)
	if not fallen.is_empty():
		defender_fallen.emit(fallen)
	return dealt

func rock_impact(point: Vector2, radius: float, damage: float, stun_time: float = 0.0) -> int:
	# The same area-damage path is used by Sapper blasts so towers, Wardens,
	# and barracks soldiers all receive friendly-fire-aware AoE damage.
	var center := to_local(point)
	impacts.append({"pos": center, "radius": maxf(12.0, radius), "life": ROCK_IMPACT_FX_TIME, "duration": ROCK_IMPACT_FX_TIME, "seed": randi() & 255})
	if not running:
		return 0
	var hits := 0
	var dealt := 0.0
	var fallen := PackedVector2Array()
	for tower in towers:
		if bool(tower.alive) and center.distance_to(tower.pos) <= radius + 17.0:
			var d := _hurt_tower(tower, damage, stun_time, fallen)
			if d > 0.0:
				hits += 1
				dealt += d
	for warden in wardens:
		if bool(warden.alive) and center.distance_to(warden.pos) <= radius + 14.0:
			var d := _hurt_warden(warden, damage, stun_time, fallen)
			if d > 0.0:
				hits += 1
				dealt += d
	for soldier in soldiers:
		if bool(soldier.alive) and center.distance_to(soldier.pos) <= radius + 9.0:
			var d := _hurt_soldier(soldier, damage, stun_time, fallen)
			if d > 0.0:
				hits += 1
				dealt += d
	# Rock Lobba and Sapper blast impacts affect the Kingdom's field army too.
	if human_army != null and is_instance_valid(human_army) and human_army.has_method("damage_area"):
		var human_hits: int = int(human_army.call("damage_area", human_army.to_local(point), radius, damage))
		hits += human_hits
	if dealt > 0.0:
		defenders_damaged.emit(dealt, point)
	if not fallen.is_empty():
		defender_fallen.emit(fallen)
	return hits

## Finds the closest reachable approach point to a living defender/tower.
## Targets outside the road network or behind an unapproachable wall are ignored;
## Sappers keep following their route and rescan instead of standing idle.
func nearest_sapper_target(from_global: Vector2) -> Vector2:
	if navigation == null:
		return Vector2.INF
	var origin := navigation.layout.to_local(from_global)
	var best_point := Vector2.INF
	var best_distance := INF
	for tower in towers:
		if not bool(tower.alive):
			continue
		var target_local := navigation.layout.to_local(to_global(tower.pos))
		var approach := _sapper_approach_point(origin, target_local, 23.0)
		if approach == Vector2.INF:
			continue
		var score := origin.distance_squared_to(approach)
		if score < best_distance:
			best_distance = score
			best_point = approach
	for warden in wardens:
		if not bool(warden.alive):
			continue
		var target_local := navigation.layout.to_local(to_global(warden.pos))
		var approach := _sapper_approach_point(origin, target_local, 18.0)
		if approach == Vector2.INF:
			continue
		var score := origin.distance_squared_to(approach)
		if score < best_distance:
			best_distance = score
			best_point = approach
	for soldier in soldiers:
		if not bool(soldier.alive):
			continue
		var target_local := navigation.layout.to_local(to_global(soldier.pos))
		var approach := _sapper_approach_point(origin, target_local, 12.0)
		if approach == Vector2.INF:
			continue
		var score := origin.distance_squared_to(approach)
		if score < best_distance:
			best_distance = score
			best_point = approach
	return navigation.layout.to_global(best_point) if best_point != Vector2.INF else Vector2.INF

func _sapper_approach_point(origin: Vector2, target: Vector2, target_radius: float) -> Vector2:
	var bounds := Vector2(navigation.map_size)
	if target.x < 0.0 or target.y < 0.0 or target.x > bounds.x or target.y > bounds.y:
		return Vector2.INF
	if origin.distance_to(target) > SAPPER_MAX_TARGET_DISTANCE:
		return Vector2.INF
	var base_radius := target_radius + SAPPER_APPROACH_RADIUS + SAPPER_APPROACH_PADDING
	var best := Vector2.INF
	var best_distance := INF
	for ring in range(3):
		var radius := base_radius + float(ring) * 15.0
		for sample in range(12):
			var angle := TAU * float(sample) / 12.0
			var candidate := target + Vector2.RIGHT.rotated(angle) * radius
			if not navigation.geometry.safe(candidate, SAPPER_APPROACH_RADIUS):
				continue
			if navigation.flow_at(candidate).length_squared() <= 0.05:
				continue
			if not _sapper_path_clear(origin, candidate):
				continue
			var distance_sq := origin.distance_squared_to(candidate)
			if distance_sq < best_distance:
				best_distance = distance_sq
				best = candidate
	return best

func _sapper_path_clear(from_point: Vector2, to_point: Vector2) -> bool:
	var distance := from_point.distance_to(to_point)
	var steps := clampi(ceili(distance / 16.0), 2, 80)
	for step in range(1, steps):
		var sample := from_point.lerp(to_point, float(step) / float(steps))
		if not navigation.geometry.safe(sample, SAPPER_APPROACH_RADIUS):
			return false
	return true

func sapper_approach_still_valid(from_global: Vector2, approach_global: Vector2) -> bool:
	if navigation == null or approach_global == Vector2.INF:
		return false
	var from_point: Vector2 = navigation.layout.to_local(from_global)
	var approach_point: Vector2 = navigation.layout.to_local(approach_global)
	var bounds := Vector2(navigation.map_size)
	if approach_point.x < 0.0 or approach_point.y < 0.0 or approach_point.x >= bounds.x or approach_point.y >= bounds.y:
		return false
	if not navigation.geometry.safe(approach_point, SAPPER_APPROACH_RADIUS):
		return false
	return _sapper_path_clear(from_point, approach_point)

func _archer_line_of_sight_clear(from_global: Vector2, target_global: Vector2) -> bool:
	if navigation == null or navigation.layout == null:
		return true
	var from_point: Vector2 = navigation.layout.to_local(from_global)
	var target_point: Vector2 = navigation.layout.to_local(target_global)
	var bounds := Vector2(navigation.map_size)
	if target_point.x < 0.0 or target_point.y < 0.0 or target_point.x >= bounds.x or target_point.y >= bounds.y:
		return false
	var wall_regions: Array = archer_wall_regions
	if wall_regions.is_empty():
		return true
	var distance := from_point.distance_to(target_point)
	var steps := clampi(ceili(distance / 10.0), 2, 80)
	# Stop short of the tower itself: tower foundations can overlap their own wall.
	for step in range(1, steps - 1):
		var sample := from_point.lerp(target_point, float(step) / float(steps))
		for wall_region in wall_regions:
			var wall_points: PackedVector2Array = wall_region.get("points", PackedVector2Array())
			if wall_points.size() >= 3 and Geometry2D.is_point_in_polygon(sample, wall_points):
				return false
	return true

func nearest_archer_target(from_global: Vector2, max_range: float) -> Vector2:
	var best := Vector2.INF
	var best_distance := max_range * max_range
	for tower in towers:
		if not bool(tower.alive):
			continue
		var tower_world: Vector2 = to_global(tower.pos)
		var distance_sq: float = from_global.distance_squared_to(tower_world)
		if distance_sq > best_distance:
			continue
		if not _archer_line_of_sight_clear(from_global, tower_world):
			continue
		best_distance = distance_sq
		best = tower_world
	# Wardens are valid siege targets too: archers use their bows against them.
	for warden in wardens:
		if not bool(warden.alive):
			continue
		var warden_world: Vector2 = to_global(warden.pos)
		var distance_sq: float = from_global.distance_squared_to(warden_world)
		if distance_sq > best_distance:
			continue
		if not _archer_line_of_sight_clear(from_global, warden_world):
			continue
		best_distance = distance_sq
		best = warden_world
	# NEW: shoot at the Kingdom's field army too. This includes both Levy and
	# Men-at-Arms because HumanArmy keeps them in one packed array.
	if human_army != null and is_instance_valid(human_army) and human_army.running:
		for i in range(human_army.count):
			if human_army.alive[i] == 0:
				continue
			var human_world: Vector2 = human_army.to_global(human_army.positions[i])
			var distance_sq: float = from_global.distance_squared_to(human_world)
			if distance_sq > best_distance:
				continue
			if not _archer_line_of_sight_clear(from_global, human_world):
				continue
			best_distance = distance_sq
			best = human_world
	return best

func nearest_archer_tower(from_global: Vector2, max_range: float) -> Vector2:
	return nearest_archer_target(from_global, max_range)

func goblin_archer_shot(from_global: Vector2, target_global: Vector2, damage: float) -> bool:
	if not running or damage <= 0.0 or target_global == Vector2.INF:
		return false
	goblin_arrows.append({
		"pos": to_local(from_global),
		"target": to_local(target_global),
		"damage": damage,
		"life": GOBLIN_ARCHER_ARROW_LIFETIME,
	})
	return true

func _update_goblin_arrows(delta: float) -> void:
	var i := 0
	while i < goblin_arrows.size():
		var arrow: Dictionary = goblin_arrows[i]
		var pos: Vector2 = arrow.pos
		var target: Vector2 = arrow.target
		arrow.life = float(arrow.life) - delta
		var distance := pos.distance_to(target)
		if distance <= GOBLIN_ARCHER_ARROW_HIT_RADIUS or distance <= GOBLIN_ARCHER_ARROW_SPEED * delta:
			# NEW: check the Kingdom field army first. If the arrow landed on a
			# human, damage that human instead of the tower/warden scan.
			var hit_human := false
			if human_army != null and is_instance_valid(human_army) and human_army.running:
				var human_uid: int = human_army.nearest_uid_in_radius(
					human_army.to_local(to_global(target)),
					GOBLIN_ARCHER_ARROW_HIT_RADIUS
				)
				if human_uid >= 0:
					human_army.damage_uid(human_uid, float(arrow.damage))
					hit_human = true
			if hit_human:
				goblin_arrows.remove_at(i)
				continue
			var hit_tower: Dictionary = {}
			var hit_warden: Dictionary = {}
			var best_sq := GOBLIN_ARCHER_ARROW_HIT_RADIUS * GOBLIN_ARCHER_ARROW_HIT_RADIUS
			for tower in towers:
				if not bool(tower.alive):
					continue
				var tower_position: Vector2 = tower.pos
				var d2: float = tower_position.distance_squared_to(target)
				if d2 <= best_sq:
					best_sq = d2
					hit_tower = tower
					hit_warden = {}
			for warden in wardens:
				if not bool(warden.alive):
					continue
				var warden_position: Vector2 = warden.pos
				var d2: float = warden_position.distance_squared_to(target)
				if d2 <= best_sq:
					best_sq = d2
					hit_tower = {}
					hit_warden = warden
			if not hit_tower.is_empty():
				var fallen := PackedVector2Array()
				var dealt := _hurt_tower(hit_tower, float(arrow.damage), 0.0, fallen)
				if dealt > 0.0:
					defenders_damaged.emit(dealt, to_global(hit_tower.pos))
				if not fallen.is_empty():
					tower_kills += fallen.size()
					defender_fallen.emit(fallen)
			elif not hit_warden.is_empty():
				var fallen := PackedVector2Array()
				var dealt := _hurt_warden(hit_warden, float(arrow.damage), 0.0, fallen)
				if dealt > 0.0:
					defenders_damaged.emit(dealt, to_global(hit_warden.pos))
				if not fallen.is_empty():
					defender_fallen.emit(fallen)
			goblin_arrows.remove_at(i)
			continue
		if float(arrow.life) <= 0.0:
			goblin_arrows.remove_at(i)
			continue
		arrow.pos = pos.move_toward(target, GOBLIN_ARCHER_ARROW_SPEED * delta)
		i += 1

func _update_warboss(delta: float) -> void:
	if not swarm.warboss_active:
		warboss_swing_timer = 0.0
		return
	var center := to_local(swarm.warboss_pos)
	var aim_target := Vector2.INF
	var aim_dist := INF
	for tower in towers:
		if bool(tower.alive) and center.distance_to(tower.pos) <= WARBOSS_CLEAVE_RADIUS + 17.0 and center.distance_squared_to(tower.pos) < aim_dist:
			aim_dist = center.distance_squared_to(tower.pos)
			aim_target = tower.pos
	for warden in wardens:
		if bool(warden.alive) and center.distance_to(warden.pos) <= WARBOSS_CLEAVE_RADIUS + 14.0 and center.distance_squared_to(warden.pos) < aim_dist:
			aim_dist = center.distance_squared_to(warden.pos)
			aim_target = warden.pos
	for soldier in soldiers:
		if bool(soldier.alive) and center.distance_to(soldier.pos) <= WARBOSS_CLEAVE_RADIUS + 9.0 and center.distance_squared_to(soldier.pos) < aim_dist:
			aim_dist = center.distance_squared_to(soldier.pos)
			aim_target = soldier.pos
	if aim_target != Vector2.INF and center.distance_squared_to(aim_target) > 0.01:
		warboss_slash_aim = (aim_target - center).normalized()
	warboss_swing_timer += delta
	if warboss_swing_timer < WARBOSS_CLEAVE_INTERVAL:
		return
	warboss_swing_timer -= WARBOSS_CLEAVE_INTERVAL
	warboss_slash = 0.3
	swarm.trigger_warboss_swing(warboss_slash_aim)
	var dealt := 0.0
	var fallen := PackedVector2Array()
	for tower in towers:
		if bool(tower.alive) and center.distance_to(tower.pos) <= WARBOSS_CLEAVE_RADIUS + 17.0:
			dealt += _hurt_tower(tower, WARBOSS_CLEAVE_DAMAGE, 0.0, fallen)
	for warden in wardens:
		if bool(warden.alive) and center.distance_to(warden.pos) <= WARBOSS_CLEAVE_RADIUS + 14.0:
			dealt += _hurt_warden(warden, WARBOSS_CLEAVE_DAMAGE, 0.0, fallen)
	for soldier in soldiers:
		if bool(soldier.alive) and center.distance_to(soldier.pos) <= WARBOSS_CLEAVE_RADIUS + 9.0:
			dealt += _hurt_soldier(soldier, WARBOSS_CLEAVE_DAMAGE, 0.0, fallen)
	# Warboss also cleaves the Kingdom field army if it is close enough.
	if human_army != null and is_instance_valid(human_army) and human_army.has_method("damage_area"):
		human_army.call("damage_area", human_army.to_local(swarm.warboss_pos), WARBOSS_CLEAVE_RADIUS, WARBOSS_CLEAVE_DAMAGE)
	if dealt > 0.0:
		defenders_damaged.emit(dealt, swarm.warboss_pos)
	if not fallen.is_empty():
		defender_fallen.emit(fallen)

func _update_towers(delta: float) -> void:
	for tower in towers:
		if not bool(tower.alive) or float(tower.stun) > 0.0:
			continue
		var origin := to_global(tower.pos)
		var boss_in_range: bool = swarm.warboss_active and origin.distance_to(swarm.warboss_pos) <= float(tower.radius) * range_multiplier
		if boss_in_range:
			swarm.damage_warboss(WARBOSS_TOWER_DPS * delta)
		tower.time = minf(float(tower.time) + delta, float(tower.interval))
		if float(tower.time) < float(tower.interval):
			continue
		var target := swarm.query_nearest(towers.find(tower), origin, float(tower.radius) * range_multiplier)
		if target == Vector2.INF:
			continue
		tower.time = 0.0
		tower.aim = (target - origin).normalized()
		tower.recoil = 0.16
		tower.shots = int(tower.shots) + 1
		tower_shots += 1
		arrows.append({
			"pos": origin + Vector2(tower.aim) * 16.0,
			"target": target,
			"life": ARROW_LIFE,
			"damage": -float(tower.damage) if bool(tower.one_shot) else float(tower.damage),
		})

func _update_arrows(delta: float) -> void:
	var i := 0
	while i < arrows.size():
		var arrow: Dictionary = arrows[i]
		var pos: Vector2 = arrow.pos
		var target: Vector2 = arrow.target
		arrow.life = float(arrow.life) - delta
		if pos.distance_to(target) <= maxf(ARROW_HIT_RADIUS, ARROW_SPEED * delta):
			swarm.hit_nearest(target, ARROW_TRACK_RADIUS, float(arrow.damage))
			arrows.remove_at(i)
			continue
		if float(arrow.life) <= 0.0:
			arrows.remove_at(i)
			continue
		arrow.pos = pos.move_toward(target, ARROW_SPEED * delta)
		i += 1

func _update_wardens(delta: float) -> void:
	for warden in wardens:
		if not warden.alive:
			continue
		var center := to_global(warden.pos)
		var reach: float = float(warden.reach)
		var stunned: bool = float(warden.stun) > 0.0
		if not stunned:
			var boss_in_reach: bool = swarm.warboss_active and center.distance_to(swarm.warboss_pos) <= reach + 14.0
			if boss_in_reach:
				swarm.damage_warboss(WARBOSS_WARDEN_DPS * delta)
			warden.time = minf(float(warden.time) + delta, float(warden.interval))
			var swung := false
			if float(warden.time) >= float(warden.interval):
				var best_aim := swarm.best_arc_direction(center, reach, WARDEN_SWING_ARC, warden.aim)
				if best_aim != Vector2.INF:
					warden.aim = best_aim
					if swarm.damage_arc(center, best_aim, reach, WARDEN_SWING_ARC, float(warden.damage), -1, bool(warden.one_shot), true) > 0:
						warden.time = 0.0
						warden.swing = 0.28
						knight_kills += swarm.last_deaths
						swung = true
				elif boss_in_reach:
					var to_boss := swarm.warboss_pos - center
					if to_boss.length_squared() > 0.01:
						warden.aim = to_boss.normalized()
					warden.time = 0.0
					warden.swing = 0.28
					swung = true
			if not swung and float(warden.swing) <= 0.0 and swarm.nearest_in_radius(center, reach) == Vector2.INF:
				var approaching_uid := swarm.nearest_uid_in_radius(center, WARDEN_ENGAGE_RADIUS)
				var approaching: Vector2 = swarm.goblin_position(approaching_uid) if approaching_uid >= 0 else Vector2.INF
				if approaching != Vector2.INF and approaching.distance_squared_to(center) > 1.0:
					warden.aim = (approaching - center).normalized()
		warden.contact = float(warden.contact) + delta
		if float(warden.contact) >= CONTACT_INTERVAL:
			warden.contact = float(warden.contact) - CONTACT_INTERVAL
			var incoming := swarm.combat_damage_in_radius(center, minf(reach, WARDEN_BLOCK_RADIUS + 18.0), CONTACT_MAX_HITS, false, true)
			if incoming > 0:
				defenders_damaged.emit(incoming, center)
				warden.health = maxf(0.0, float(warden.health) - incoming)
				warden.flash = 0.2
				if float(warden.health) <= 0.0:
					warden.alive = false
					warden.stun = 0.0
					navigation.remove_blocker(int(warden.blocker_id))
					warden.blocker_id = -1
					defender_fallen.emit(PackedVector2Array([center]))
					continue

func _update_soldiers(delta: float) -> void:
	for soldier in soldiers:
		if not soldier.alive:
			soldier.respawn_timer = float(soldier.respawn_timer) - delta
			if float(soldier.respawn_timer) <= 0.0:
				var tower: Dictionary = barracks[int(soldier.tower)]
				soldier.alive = true
				soldier.health = soldier.health_max
				soldier.stun = 0.0
				soldier.pos = to_local(navigation.relocate(to_global(tower.rally)))
				soldier.aim = Vector2.LEFT
				soldier.contact = 0.0
				soldier.time = float(soldier.interval)
				soldier.scan_timer = 0.0
				soldier.cached_target = Vector2.INF
				soldier.blocker_id = navigation.add_blocker(to_global(soldier.pos), SOLDIER_BLOCK_RADIUS, 0.0)
			continue

		var home_global := to_global(soldier.home)
		var pos_global := to_global(soldier.pos)
		var aggro: float = float(soldier.aggro_radius)
		var stunned: bool = float(soldier.stun) > 0.0
		if not stunned:
			soldier.scan_timer = float(soldier.scan_timer) - delta
			if float(soldier.scan_timer) <= 0.0:
				soldier.scan_timer = SOLDIER_SCAN_INTERVAL
				soldier.cached_target = swarm.most_attractive_in_radius(home_global, aggro)
			var target: Vector2 = soldier.cached_target
			if swarm.warboss_active and home_global.distance_to(swarm.warboss_pos) <= aggro:
				if target == Vector2.INF or pos_global.distance_to(swarm.warboss_pos) < pos_global.distance_to(target):
					target = swarm.warboss_pos
			var desired_pos := to_global(soldier.slot)
			var stop_distance := 4.0
			if target != Vector2.INF:
				desired_pos = target
				stop_distance = SOLDIER_BLOCK_RADIUS + 8.0
				var to_enemy := target - pos_global
				if to_enemy.length_squared() > 0.01:
					soldier.aim = to_enemy.normalized()
			else:
				var to_slot := desired_pos - pos_global
				if to_slot.length_squared() > 4.0:
					soldier.aim = to_slot.normalized()

			if pos_global.distance_to(desired_pos) > stop_distance:
				var motion := (desired_pos - pos_global).normalized() * SOLDIER_SPEED * delta
				var next := pos_global + motion
				if next.distance_to(home_global) <= aggro and navigation.geometry.safe(next, SOLDIER_BLOCK_RADIUS):
					pos_global = next
				else:
					var slid := navigation.slide_step(pos_global, motion, SOLDIER_BLOCK_RADIUS, motion.normalized())
					if slid != pos_global and slid.distance_to(home_global) <= aggro:
						pos_global = slid
			soldier.pos = to_local(pos_global)
			navigation.update_blocker(int(soldier.blocker_id), pos_global)

		soldier.time = minf(float(soldier.time) + delta, float(soldier.interval))
		if not stunned:
			if swarm.warboss_active and pos_global.distance_to(swarm.warboss_pos) <= SOLDIER_MELEE_REACH + 14.0:
				swarm.damage_warboss(WARBOSS_SOLDIER_DPS * delta)
				if float(soldier.time) >= float(soldier.interval):
					soldier.time = 0.0
					soldier.swing = 0.24
			if float(soldier.time) >= float(soldier.interval):
				if swarm.damage_arc(pos_global, soldier.aim, SOLDIER_MELEE_REACH, SOLDIER_SWING_ARC, float(soldier.damage), SOLDIER_MAX_TARGETS, false, true) > 0:
					soldier.time = 0.0
					soldier.swing = 0.24
					knight_kills += swarm.last_deaths

		soldier.contact = float(soldier.contact) + delta
		if float(soldier.contact) >= CONTACT_INTERVAL:
			soldier.contact = float(soldier.contact) - CONTACT_INTERVAL
			var incoming := swarm.combat_damage_in_radius(pos_global, SOLDIER_CONTACT_RADIUS, SOLDIER_MAX_ATTACKERS, true)
			if incoming > 0:
				defenders_damaged.emit(incoming, pos_global)
				soldier.health = maxf(0.0, float(soldier.health) - incoming)
				soldier.flash = 0.2
				if float(soldier.health) <= 0.0:
					soldier.alive = false
					soldier.stun = 0.0
					soldier.respawn_timer = float(soldier.respawn_time)
					navigation.remove_blocker(int(soldier.blocker_id))
					soldier.blocker_id = -1
					defender_fallen.emit(PackedVector2Array([pos_global]))

func _process(delta: float) -> void:
	if running and not goblin_arrows.is_empty():
		_update_goblin_arrows(delta)
	queue_redraw()
	if fx != null:
		fx.queue_redraw()

func _draw() -> void:
	for tower in towers:
		if running:
			var reach: float = float(tower.radius) * range_multiplier
			draw_circle(tower.pos, reach, Color(0.62, 0.75, 0.87, 0.045))
			draw_arc(tower.pos, reach, 0, TAU, 64, Color(0.62, 0.75, 0.87, 0.22), 1.5, true)
		_draw_tower(tower)
	for barrack in barracks:
		if running:
			var r: float = float(barrack.aggro_radius)
			draw_circle(barrack.rally, r, Color(0.85, 0.76, 0.48, 0.045))
			draw_arc(barrack.rally, r, 0, TAU, 48, Color(0.85, 0.76, 0.48, 0.22), 1.5, true)
			draw_line(barrack.pos, barrack.rally, Color(0.85, 0.76, 0.48, 0.2), 1.5, true)
		_draw_barracks(barrack)
	for warden in wardens:
		_draw_warden(warden)
	for soldier in soldiers:
		_draw_soldier(soldier)

func _draw_overlay(canvas: CanvasItem) -> void:
	for goblin_arrow in goblin_arrows:
		var arrow_pos: Vector2 = goblin_arrow.pos
		var arrow_target: Vector2 = goblin_arrow.target
		var arrow_direction := (arrow_target - arrow_pos).normalized() if arrow_target.distance_squared_to(arrow_pos) > 0.01 else Vector2.RIGHT
		canvas.draw_line(arrow_pos - arrow_direction * 9.0, arrow_pos, Color("c8e6a0"), 1.5, true)
		canvas.draw_line(arrow_pos - arrow_direction * 9.0, arrow_pos - arrow_direction * 12.0 - arrow_direction.orthogonal() * 2.0, Color("f4edcf"), 1.0, true)
	for arrow in arrows:
		var pos := to_local(arrow.pos)
		var target := to_local(arrow.target)
		var direction := (target - pos).normalized() if target.distance_squared_to(pos) > 0.01 else Vector2.RIGHT
		canvas.draw_line(pos - direction * 15.0, pos, Color("f6e7b8"), 2.0, true)
		canvas.draw_line(pos - direction * 15.0, pos - direction * 19.0 - direction.orthogonal() * 3.0, Color("d8c58e"), 1.5, true)
		canvas.draw_line(pos - direction * 15.0, pos - direction * 19.0 + direction.orthogonal() * 3.0, Color("d8c58e"), 1.5, true)
	_draw_impacts_fx(canvas)
	_draw_warboss_cleave_fx(canvas)
	for tower in towers:
		if bool(tower.alive) and float(tower.health) < float(tower.health_max):
			_draw_defender_bar(canvas, tower.pos + Vector2(0, -36), float(tower.health) / maxf(1.0, float(tower.health_max)), 46.0)
		if bool(tower.alive) and float(tower.stun) > 0.0:
			_draw_stun(canvas, tower.pos + Vector2(0, -48), 16.0)
	for warden in wardens:
		_draw_warden_fx(canvas, warden)
		if bool(warden.alive) and float(warden.stun) > 0.0:
			_draw_stun(canvas, warden.pos + Vector2(0, -42), 14.0)
	for soldier in soldiers:
		_draw_soldier_fx(canvas, soldier)
		if bool(soldier.alive) and float(soldier.stun) > 0.0:
			_draw_stun(canvas, soldier.pos + Vector2(0, -30), 10.0)

func _draw_defender_bar(canvas: CanvasItem, pos: Vector2, ratio: float, width: float) -> void:
	var clamped := clampf(ratio, 0.0, 1.0)
	canvas.draw_rect(Rect2(pos + Vector2(-width * 0.5 - 1.0, -1.0), Vector2(width + 2.0, 6.0)), Color(0.05, 0.07, 0.09, 0.86))
	canvas.draw_rect(Rect2(pos + Vector2(-width * 0.5, 0), Vector2(width * clamped, 4.0)), Color("7fd08a") if clamped > 0.4 else Color("e07a5f"))
	canvas.draw_rect(Rect2(pos + Vector2(-width * 0.5, 0), Vector2(width, 4.0)), Color(0.85, 0.82, 0.72, 0.35), false, 1.0)

func _draw_impacts_fx(canvas: CanvasItem) -> void:
	for impact in impacts:
		var t := 1.0 - clampf(float(impact.life) / float(impact.duration), 0.0, 1.0)
		var p: Vector2 = impact.pos
		var radius: float = float(impact.radius)
		var fade := 1.0 - t
		var seed: int = int(impact.seed)
		canvas.draw_circle(p, radius * (0.30 + 0.70 * t), Color(0.72, 0.62, 0.46, 0.10 * fade))
		canvas.draw_arc(p, radius * (0.45 + 0.55 * t), 0, TAU, 48, Color(0.98, 0.85, 0.58, 0.72 * fade), 3.0, true)
		canvas.draw_arc(p, radius * (0.28 + 0.36 * t), 0, TAU, 36, Color(1.0, 0.93, 0.74, 0.42 * fade), 1.5, true)
		for k in range(9):
			var angle := TAU * float(k) / 9.0 + float(seed % 13) * 0.47
			var speed := 0.45 + 0.55 * float((k * 7 + seed) % 11) / 11.0
			var dist := radius * t * speed
			var chunk := p + Vector2.RIGHT.rotated(angle) * dist + Vector2(0, 18.0 * t * t)
			var chunk_r := (3.0 + float((k + seed) % 3) * 1.4) * fade
			if chunk_r > 0.4:
				canvas.draw_circle(chunk, chunk_r, Color(0.55, 0.46, 0.35, 0.9 * fade))
				canvas.draw_circle(chunk + Vector2(-chunk_r * 0.25, -chunk_r * 0.25), chunk_r * 0.45, Color(0.78, 0.69, 0.54, 0.85 * fade))
		if t < 0.28:
			var flash := 1.0 - t / 0.28
			canvas.draw_circle(p, radius * 0.42 * flash, Color(1.0, 0.95, 0.8, 0.45 * flash))
			for k in range(6):
				var a := TAU * float(k) / 6.0 + float(seed) * 0.3
				canvas.draw_line(p + Vector2.RIGHT.rotated(a) * radius * 0.15, p + Vector2.RIGHT.rotated(a) * radius * (0.55 + 0.2 * t), Color(1.0, 0.94, 0.76, 0.6 * flash), 2.0, true)

func _draw_warboss_cleave_fx(canvas: CanvasItem) -> void:
	if warboss_slash <= 0.0 or not swarm.warboss_active:
		return
	var p := to_local(swarm.warboss_pos)
	var frac := clampf(warboss_slash / 0.3, 0.0, 1.0)
	var aim_angle := warboss_slash_aim.angle()
	var sweep := (1.0 - frac) * 2.3
	canvas.draw_arc(p, WARBOSS_CLEAVE_RADIUS, aim_angle - 1.15 + sweep, aim_angle + 1.15, 32, Color(1.0, 0.82, 0.5, 0.66 * frac), 7.0, true)
	canvas.draw_arc(p, WARBOSS_CLEAVE_RADIUS - 9.0, aim_angle - 0.95 + sweep, aim_angle + 0.85, 24, Color(1.0, 0.92, 0.7, 0.5 * frac), 3.0, true)
	canvas.draw_arc(p, WARBOSS_CLEAVE_RADIUS * 0.55, 0, TAU, 32, Color(0.91, 0.47, 0.25, 0.22 * frac), 2.0, true)

func _draw_stun(canvas: CanvasItem, p: Vector2, radius: float) -> void:
	var t := Time.get_ticks_msec() * 0.006
	for k in range(3):
		var a := t + TAU * float(k) / 3.0
		var star := p + Vector2(cos(a) * radius * 0.85, sin(a) * radius * 0.34)
		var r := 2.4 + 0.7 * sin(t * 2.0 + float(k))
		canvas.draw_line(star + Vector2(-r, 0), star + Vector2(r, 0), Color("ffe27a"), 1.6, true)
		canvas.draw_line(star + Vector2(0, -r), star + Vector2(0, r), Color("ffe27a"), 1.6, true)
		canvas.draw_circle(star, r * 0.45, Color("fff4c9"))
	var orbit := p + Vector2(0, -radius * 0.7)
	canvas.draw_arc(orbit, radius * 0.9, 0, TAU, 20, Color(1.0, 0.88, 0.45, 0.28), 1.4, true)

func _draw_sprite_centered(tex: Texture2D, p: Vector2, height: float, offset_y: float = 0.0, modulate: Color = Color.WHITE) -> void:
	var w := height * float(tex.get_width()) / maxf(1.0, float(tex.get_height()))
	var rect := Rect2(p + Vector2(-w * 0.5, -height * 0.5 + offset_y), Vector2(w, height))
	draw_texture_rect(tex, rect, false, modulate)

func _draw_tower(tower: Dictionary) -> void:
	var p: Vector2 = tower.pos
	var aim: Vector2 = tower.aim
	var kick: float = float(tower.recoil) / 0.16
	if archer_tower_texture != null:
		draw_circle(p + Vector2(2, 6), 19.0, Color(0.08, 0.1, 0.12, 0.35))
		var mod := Color.WHITE if bool(tower.alive) else Color(0.36, 0.34, 0.32, 0.65)
		_draw_sprite_centered(archer_tower_texture, p, 48.0, -4.0, mod)
		if bool(tower.alive) and kick > 0.0:
			draw_circle(p + aim * 20.0, 3.0 + 4.0 * kick, Color(1.0, 0.86, 0.5, 0.55 * kick))
		if bool(tower.alive) and float(tower.stun) > 0.0:
			draw_circle(p, 15.0, Color(0.35, 0.42, 0.5, 0.22))
		return
	if not bool(tower.alive):
		draw_circle(p + Vector2(2, 4), 18.0, Color(0.08, 0.1, 0.12, 0.35))
		draw_colored_polygon(PackedVector2Array([p + Vector2(-17, 12), p + Vector2(-11, -4), p + Vector2(-2, 4), p + Vector2(4, -8), p + Vector2(13, 2), p + Vector2(18, 13)]), Color("555a5f"))
		draw_colored_polygon(PackedVector2Array([p + Vector2(-9, 12), p + Vector2(-3, 0), p + Vector2(4, 8), p + Vector2(9, 12)]), Color("8a8b82"))
		draw_line(p + Vector2(-10, -2), p + Vector2(5, 10), Color("4a3524"), 2.5, true)
		draw_line(p + Vector2(12, -3), p + Vector2(-2, 9), Color("6a4a2e"), 2.0, true)
		draw_circle(p + Vector2(10, -5), 5.0, Color(0.62, 0.64, 0.62, 0.7))
		return
	draw_circle(p + Vector2(3, 5), 19.0, Color(0.08, 0.1, 0.12, 0.35))
	draw_rect(Rect2(p + Vector2(-17, -17), Vector2(34, 34)), Color("4e5258"))
	draw_rect(Rect2(p + Vector2(-14, -14), Vector2(28, 28)), Color("9a9b93"))
	for corner in [Vector2(-17, -17), Vector2(9, -17), Vector2(-17, 9), Vector2(9, 9)]:
		draw_rect(Rect2(p + corner, Vector2(8, 8)), Color("c2c1b4"))
	draw_circle(p, 12.5, Color("5c4630"))
	draw_circle(p, 10.0, Color("8a6a45"))
	draw_circle(p + Vector2(-1.5, -1.5), 5.0, Color("31507a"))
	draw_circle(p + Vector2(-1.5, -1.5), 3.0, Color("e6c49a"))
	var bow := p + aim * (15.0 - 4.0 * kick)
	draw_line(p, bow, Color("2b2f36"), 3.0, true)
	draw_arc(bow + aim * 4.0, 8.0, aim.angle() - 1.25, aim.angle() + 1.25, 10, Color("d8c58e"), 2.0, true)
	draw_line(bow + aim.rotated(-1.25) * 8.0, bow + aim.rotated(1.25) * 8.0, Color("f6e7b8", 0.7), 1.0, true)
	draw_line(p + Vector2(0, -18), p + Vector2(0, -30), Color("2b2f36"), 2.0, true)
	draw_colored_polygon(PackedVector2Array([p + Vector2(0, -30), p + Vector2(11, -26.5), p + Vector2(0, -23)]), Color("8fb3d6"))
	if kick > 0.0:
		draw_circle(p + aim * 20.0, 3.0 + 4.0 * kick, Color(1.0, 0.86, 0.5, 0.55 * kick))
	if float(tower.stun) > 0.0:
		draw_circle(p, 15.0, Color(0.35, 0.42, 0.5, 0.22))

func _draw_barracks(barrack: Dictionary) -> void:
	var p: Vector2 = barrack.pos
	if knight_tower_texture != null:
		draw_circle(p + Vector2(2, 6), 21.0, Color(0.08, 0.1, 0.12, 0.35))
		_draw_sprite_centered(knight_tower_texture, p, 50.0, -4.0)
	else:
		draw_circle(p + Vector2(3, 5), 21.0, Color(0.08, 0.1, 0.12, 0.35))
		draw_rect(Rect2(p + Vector2(-19, -17), Vector2(38, 34)), Color("464a50"))
		draw_rect(Rect2(p + Vector2(-16, -14), Vector2(32, 28)), Color("8d8f88"))
		draw_rect(Rect2(p + Vector2(-12, -10), Vector2(24, 20)), Color("6a4b32"))
		draw_rect(Rect2(p + Vector2(-5, 6), Vector2(10, 11)), Color("261d17"))
		draw_line(p + Vector2(0, -18), p + Vector2(0, -31), Color("2b2f36"), 2.0, true)
		draw_colored_polygon(PackedVector2Array([p + Vector2(0, -31), p + Vector2(12, -27), p + Vector2(0, -23)]), Color("d9c27a"))
	var r: Vector2 = barrack.rally
	draw_line(r, r + Vector2(0, -14), Color("2b2f36"), 1.5, true)
	draw_colored_polygon(PackedVector2Array([r + Vector2(0, -14), r + Vector2(7, -11), r + Vector2(0, -8)]), Color("d9c27a"))

func _directional_texture(aim: Vector2, south: Texture2D, north: Texture2D, east: Texture2D, west: Texture2D) -> Texture2D:
	if absf(aim.x) >= absf(aim.y):
		if aim.x >= 0.0 and east != null:
			return east
		if aim.x < 0.0 and west != null:
			return west
	elif aim.y < 0.0:
		if north != null:
			return north
		if aim.x >= 0.0 and east != null:
			return east
		if west != null:
			return west
	else:
		if south != null:
			return south
		if aim.x >= 0.0 and east != null:
			return east
		if west != null:
			return west
	for tex in [south, west, east, north]:
		if tex != null:
			return tex
	return null

func _warden_texture_for(aim: Vector2) -> Texture2D:
	return _directional_texture(aim, warden_south_texture, warden_north_texture, warden_east_texture, warden_west_texture)

func _knight_texture_for(aim: Vector2) -> Texture2D:
	return _directional_texture(aim, knight_south_texture, knight_north_texture, knight_east_texture, knight_west_texture)

func _draw_warden(warden: Dictionary) -> void:
	var p: Vector2 = warden.pos
	var tex := _warden_texture_for(Vector2(warden.aim))
	if tex != null:
		if not warden.alive:
			draw_circle(p + Vector2(2, 3), 13.0, Color(0.25, 0.22, 0.2, 0.45))
			_draw_sprite_centered(tex, p, 34.0, 2.0, Color(0.45, 0.42, 0.42, 0.55))
			return
		var hurt_tex: float = float(warden.flash) / 0.2
		draw_circle(p + Vector2(2, 5), 16.0, Color(0.08, 0.1, 0.12, 0.35))
		_draw_sprite_centered(tex, p, 38.0, -2.0, Color.WHITE if hurt_tex <= 0.0 else Color(1.0, 0.58, 0.50, 1.0))
		return
	if not warden.alive:
		draw_circle(p + Vector2(2, 3), 13.0, Color(0.25, 0.22, 0.2, 0.45))
		draw_circle(p + Vector2(-5, 2), 7.0, Color("7b828c"))
		draw_line(p + Vector2(-12, 9), p + Vector2(14, -8), Color("93999f"), 3.0, true)
		return
	var hurt: float = float(warden.flash) / 0.2
	draw_circle(p + Vector2(3, 5), 18.0, Color(0.08, 0.1, 0.12, 0.35))
	draw_circle(p, 16.0, Color("5b342e"))
	draw_circle(p, 13.5, Color("aeb7c2") if hurt <= 0.0 else Color("e08e7a"))
	draw_arc(p, 11.0, 0, TAU, 24, Color("6d7784"), 2.0, true)
	draw_circle(p + Vector2(0, -2), 6.0, Color("84909d"))
	draw_line(p + Vector2(0, -8), p + Vector2(0, -18), Color("e8a44e"), 2.5, true)
	draw_colored_polygon(PackedVector2Array([p + Vector2(0, -18), p + Vector2(10, -13), p + Vector2(0, -9)]), Color("c45b3b"))

func _draw_warden_fx(canvas: CanvasItem, warden: Dictionary) -> void:
	if not warden.alive:
		return
	var p: Vector2 = warden.pos
	var swing: float = float(warden.swing) / 0.28
	var aim: Vector2 = warden.aim
	var aim_angle := aim.angle()
	if _warden_texture_for(aim) == null:
		var angle := aim_angle - 1.1 + swing * 2.2
		var hand := p + Vector2.RIGHT.rotated(angle) * 13.0
		var tip := hand + Vector2.RIGHT.rotated(angle) * 28.0
		canvas.draw_line(hand, tip, Color("e4e8ee"), 3.5, true)
	if swing > 0.0:
		canvas.draw_arc(p, float(warden.reach) * 0.78, aim_angle - WARDEN_SWING_ARC, aim_angle + WARDEN_SWING_ARC, 18, Color(1.0, 0.85, 0.55, 0.65 * swing), 3.0, true)
	var ratio: float = clampf(float(warden.health) / maxf(1.0, float(warden.health_max)), 0.0, 1.0)
	canvas.draw_rect(Rect2(p + Vector2(-20, -32), Vector2(40, 5)), Color(0.06, 0.08, 0.1, 0.85))
	canvas.draw_rect(Rect2(p + Vector2(-19, -31), Vector2(38 * ratio, 3)), Color("7fd08a") if ratio > 0.4 else Color("e07a5f"))
	if float(warden.stun) > 0.0:
		canvas.draw_circle(p, 15.0, Color(0.35, 0.42, 0.5, 0.20))

func _draw_soldier(soldier: Dictionary) -> void:
	if not soldier.alive:
		return
	var p: Vector2 = soldier.pos
	var hurt: float = float(soldier.flash) / 0.2
	var tex := _knight_texture_for(Vector2(soldier.aim))
	if tex != null:
		draw_circle(p + Vector2(1.5, 5.0), 9.5, Color(0.08, 0.1, 0.12, 0.34))
		_draw_sprite_centered(tex, p, 30.0, -2.0, Color.WHITE if hurt <= 0.0 else Color(1.0, 0.58, 0.50, 1.0))
		return
	draw_circle(p + Vector2(2, 3), 10.0, Color(0.08, 0.1, 0.12, 0.3))
	draw_circle(p, 9.0, Color("2f4a6e"))
	draw_circle(p, 7.2, Color("aeb7c2") if hurt <= 0.0 else Color("e08e7a"))
	draw_circle(p + Vector2(0, -1), 3.5, Color("84909d"))

func _draw_soldier_fx(canvas: CanvasItem, soldier: Dictionary) -> void:
	if not soldier.alive:
		return
	var p: Vector2 = soldier.pos
	var swing: float = float(soldier.swing) / 0.24
	var aim_angle: float = Vector2(soldier.aim).angle()
	if _knight_texture_for(Vector2(soldier.aim)) == null:
		var angle := aim_angle - 0.8 + swing * 1.6
		var hand := p + Vector2.RIGHT.rotated(angle) * 7.0
		canvas.draw_line(hand, hand + Vector2.RIGHT.rotated(angle) * 14.0, Color("e4e8ee"), 2.0, true)
	if swing > 0.0:
		canvas.draw_arc(p, 16.0, aim_angle - 1.0, aim_angle + 0.7, 10, Color(1.0, 0.92, 0.72, 0.7 * swing), 2.0, true)
	if float(soldier.health) < float(soldier.health_max):
		var ratio: float = clampf(float(soldier.health) / maxf(1.0, float(soldier.health_max)), 0.0, 1.0)
		canvas.draw_rect(Rect2(p + Vector2(-12, -20), Vector2(24, 4)), Color(0.06, 0.08, 0.1, 0.85))
		canvas.draw_rect(Rect2(p + Vector2(-11, -19), Vector2(22 * ratio, 2)), Color("7fd08a") if ratio > 0.4 else Color("e07a5f"))
	if float(soldier.stun) > 0.0:
		canvas.draw_circle(p, 9.0, Color(0.35, 0.42, 0.5, 0.24))
