extends MultiMeshInstance2D

const Nav = preload("res://NavigationField.gd")
const Geometry = preload("res://TerrainGeometry.gd")
const FXScript = preload("res://DefenseFX.gd")
const Units = preload("res://Units.gd")
const MAX_GOBLINS := 4000
const HASH_SIZE := 11.0
const HASH_MAX_RADIUS := 110.0
const FLUID_CELL := 28.0
const CELL_LIMIT := 24
const ARRIVE_RADIUS := 40.0
const WARBOSS_RADIUS := 150.0
const WARBOSS_RING := 50.0
const WARBOSS_SPEED := 52.0
const WARBOSS_MAX_HP := 44.0
const WARBOSS_SMASH_INTERVAL := 0.9
const WARBOSS_HIT_RADIUS := 6.0
const FLOW_STRIDE := 2
const CROWD_STIFFNESS := 0.85
# Half of the 8-neighbourhood: each adjacent cell pair is visited exactly once
# per solver pass, halving pair checks compared with the full 3x3 scan.
const CROWD_FORWARD_OFFSETS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]
const SAPPER_SCAN_INTERVAL := 0.24
const SAPPER_FUSE_DURATION := 1.05
const SAPPER_FUSE_START_RADIUS := 10.0
const SAPPER_APPROACH_STOP_DISTANCE := 10.0
const SAPPER_EXPLOSION_RADIUS := 50.0
const SAPPER_EXPLOSION_DAMAGE := 10.0
const SAPPER_SPAWN_SEPARATION := 62.0
const SAPPER_SPAWN_INTERVAL := 0.45
const ARCHER_SPAWN_INTERVAL := 0.28
const ARCHER_SCAN_INTERVAL := 0.48
const ARCHER_ATTACK_INTERVAL := 1.8
const ARCHER_RANGE := 300.0
const ARCHER_DAMAGE := 1.0

@export_range(14.0, 30.0, 1.0) var sprite_width := 22.0
@export_group("Crowd Feel")
@export_range(0.0, 2.5, 0.05) var density_push := 0.55
@export_range(0.0, 1.0, 0.05) var alignment_weight := 0.25
@export_range(0.0, 0.8, 0.05) var wander_strength := 0.22
@export_range(0.0, 2.0, 0.05) var wall_cushion := 0.65
## Higher = snappier turns/accel, lower = heavier, more liquid horde momentum.
@export_range(1.0, 15.0, 0.25) var momentum := 5.5
## Slows goblins in packed areas so traffic jams ripple through the horde.
@export_range(0.0, 1.0, 0.05) var crowd_drag := 0.6
## Pace pulsing across the horde so it surges in waves instead of marching in lockstep.
@export_range(0.0, 0.3, 0.01) var pace_wave := 0.07
## Walk sway (visual only). 0 disables.
@export_range(0.0, 0.4, 0.01) var waddle := 0.12
@export_group("Performance")
## Physics budget in ms. Above this the crowd solver automatically gets cheaper.
@export_range(2.0, 16.0, 0.5) var frame_budget_ms := 6.0

signal gate_hits(damage: float, units: int)
signal exhausted
signal fallen(points: PackedVector2Array)
signal warboss_ended(fell: bool)
signal kingdom_units_killed(unit_counts: Dictionary)
signal victory_rush_ended(bonus_count: int)

@onready var navigation: Nav = $"../NavigationField"
@onready var defenses: Node = get_node_or_null("../Defenses")
var fx: Node2D
var hash_cols := 0
var hash_rows := 0
var max_unit_radius := 5.5
var hash_offsets: Array[Vector2i] = []
var fluid_cols := 0
var fluid_rows := 0
var acc_density := PackedInt32Array()
var acc_vx := PackedFloat32Array()
var acc_vy := PackedFloat32Array()
var active_cells := PackedInt32Array()
var field_density := PackedInt32Array()
var fluid_force := PackedVector2Array()
var max_health := PackedFloat32Array()
var health := PackedFloat32Array()
var gate_damages := PackedFloat32Array()
var combat_damages := PackedFloat32Array()
var unit_types := PackedInt32Array()
var collision_radii := PackedFloat32Array()
var aggro_weights := PackedFloat32Array()
var unit_traits := PackedInt32Array()
var visual_ids := PackedInt32Array()
var sapper_targets := PackedVector2Array()
var sapper_scan_timers := PackedFloat32Array()
var sapper_fuse_timers := PackedFloat32Array()
var sapper_fusing := PackedByteArray()
var archer_targets := PackedVector2Array()
var archer_scan_timers := PackedFloat32Array()
var archer_attack_cooldowns := PackedFloat32Array()
var pending_sapper_explosions := PackedVector2Array()
var sapper_count := 0
var sapper_fusing_count := 0
var pending_sapper_spawns := 0
var pending_archer_spawns := 0
var total_sapper_spawn_target := 0
var total_archer_spawn_target := 0
var goblin_spawned_count := 0
var goblin_spawn_target := 0
var sappers_spawned_count := 0
var sapper_spawn_timer := 0.0
var archer_spawn_timer := 0.0
var archers_spawned_count := 0
var processing_sapper_explosions := false
var uids := PackedInt32Array()
var uid_to_index: Dictionary = {}
var next_uid := 1
var positions := PackedVector2Array()
var previous := PackedVector2Array()
var facings := PackedVector2Array()
var previous_facings := PackedVector2Array()
var cell_of := PackedInt32Array()
var velocities := PackedVector2Array()
var speeds := PackedFloat32Array()
var wander_phase := PackedFloat32Array()
var wander_speed := PackedFloat32Array()
var tints := PackedColorArray()
var size_jitter := PackedFloat32Array()
var knockback := PackedVector2Array()
var flow_cache := PackedVector2Array()
var rally_cache := PackedVector2Array()
var cushion_cache := PackedVector2Array()
var engage_cache := PackedVector2Array()
var hash_heads := PackedInt32Array()
var hash_next := PackedInt32Array()
var instance_buffer := PackedFloat32Array()
var tank_instance_buffer := PackedFloat32Array()
var archer_instance_buffer := PackedFloat32Array()
var tank_renderer: MultiMeshInstance2D
var tank_multimesh: MultiMesh
var archer_renderer: MultiMeshInstance2D
var archer_multimesh: MultiMesh
var rng := RandomNumberGenerator.new()
var visual_rng := RandomNumberGenerator.new()
var sim_time := 0.0
var gait_clock := 0.0
var tick := 0
var limit_scale := 1.0
var had_blockers := false
var rush_time := 0.0
var rush_multiplier := 1.65
var frenzy_time := 0.0
var frenzy_multiplier := 2.0
var banner_pos := Vector2.ZERO
var banner_time := 0.0
var banner_duration := 0.0
var banner_radius := 190.0
var rally_state := PackedByteArray()
var warboss_active := false
var warboss_pos := Vector2.ZERO
var prev_warboss_pos := Vector2.ZERO
var warboss_facing := Vector2.RIGHT
var warboss_hp := 0.0
var warboss_max_hp := WARBOSS_MAX_HP
var warboss_time := 0.0
var warboss_duration := 0.0
var warboss_swing := 0.0
var warboss_swing_dir := Vector2.RIGHT
var warboss_smash_timer := 0.0
var warboss_radius := WARBOSS_RADIUS
var count := 0
var target := 5
var spawned := 0
var credit := 0.0
var spawn_slot := 0
var running := false
var ball_radius := 5.5
var diameter := 11.0
var sim_ms := 0.0
var upload_ms := 0.0
var last_deaths := 0
var speed_bonus := 1.0
var hide_bonus := 0
var bite_bonus := 0
var human_army
var human_attack_cooldowns := PackedFloat32Array()
var victory_rush_active := false
var victory_rush_time := 0.0
var victory_rush_bonus_count := 0

func _ready() -> void:
	rng.seed = 721
	visual_rng.seed = 4107
	for arr in [positions, previous, facings, previous_facings, velocities, knockback, flow_cache, rally_cache, cushion_cache, engage_cache]:
		arr.resize(MAX_GOBLINS)
	for arr in [cell_of, uids, hash_next, unit_types, unit_traits, visual_ids]:
		arr.resize(MAX_GOBLINS)
	human_attack_cooldowns.resize(MAX_GOBLINS)
	sapper_targets.resize(MAX_GOBLINS)
	sapper_scan_timers.resize(MAX_GOBLINS)
	sapper_fuse_timers.resize(MAX_GOBLINS)
	sapper_fusing.resize(MAX_GOBLINS)
	archer_targets.resize(MAX_GOBLINS)
	archer_scan_timers.resize(MAX_GOBLINS)
	archer_attack_cooldowns.resize(MAX_GOBLINS)
	for arr in [health, max_health, gate_damages, combat_damages, collision_radii, aggro_weights, speeds, wander_phase, wander_speed, size_jitter]:
		arr.resize(MAX_GOBLINS)
	engage_cache.fill(Vector2.INF)
	tints.resize(MAX_GOBLINS)
	rally_state.resize(MAX_GOBLINS)
	hash_cols = ceili(navigation.map_size.x / HASH_SIZE)
	hash_rows = ceili(navigation.map_size.y / HASH_SIZE)
	# Build a half-neighborhood large enough for the largest registered unit.
	# The zero offset handles pairs inside the same cell; all other offsets are
	# chosen once so each cross-cell pair is processed only once.
	max_unit_radius = Units.max_collision_radius()
	var cell_span := maxi(1, ceili((max_unit_radius * 2.0) / HASH_SIZE))
	hash_offsets.append(Vector2i.ZERO)
	for offset_x in range(1, cell_span + 1):
		hash_offsets.append(Vector2i(offset_x, 0))
	for row in range(cell_span):
		var offset_y := -row - 1
		for offset_x in range(-cell_span, cell_span + 1):
			hash_offsets.append(Vector2i(offset_x, offset_y))
	hash_heads.resize(hash_cols * hash_rows)
	hash_heads.fill(-1)
	fluid_cols = ceili(navigation.map_size.x / FLUID_CELL)
	fluid_rows = ceili(navigation.map_size.y / FLUID_CELL)
	var cells := fluid_cols * fluid_rows
	acc_density.resize(cells)
	acc_vx.resize(cells)
	acc_vy.resize(cells)
	field_density.resize(cells)
	fluid_force.resize(cells)
	instance_buffer.resize(MAX_GOBLINS * 12)
	tank_instance_buffer.resize(MAX_GOBLINS * 12)
	archer_instance_buffer.resize(MAX_GOBLINS * 12)
	for i in range(MAX_GOBLINS):
		instance_buffer[i * 12] = 1.0
		instance_buffer[i * 12 + 5] = 1.0
		instance_buffer[i * 12 + 8] = 1.0
		instance_buffer[i * 12 + 9] = 1.0
		instance_buffer[i * 12 + 10] = 1.0
		instance_buffer[i * 12 + 11] = 1.0
		tank_instance_buffer[i * 12] = 1.0
		tank_instance_buffer[i * 12 + 5] = 1.0
		tank_instance_buffer[i * 12 + 8] = 1.0
		tank_instance_buffer[i * 12 + 9] = 1.0
		tank_instance_buffer[i * 12 + 10] = 1.0
		tank_instance_buffer[i * 12 + 11] = 1.0
		archer_instance_buffer[i * 12] = 1.0
		archer_instance_buffer[i * 12 + 5] = 1.0
		archer_instance_buffer[i * 12 + 8] = 1.0
		archer_instance_buffer[i * 12 + 9] = 1.0
		archer_instance_buffer[i * 12 + 10] = 1.0
		archer_instance_buffer[i * 12 + 11] = 1.0
		tints[i] = Color.WHITE
		size_jitter[i] = 1.0
	_setup_renderer()
	_bind_fx_overlay()

func _bind_fx_overlay() -> void:
	fx = get_node_or_null("FX") as Node2D
	if fx == null:
		fx = FXScript.new()
		fx.name = "FX"
		fx.z_index = z_index + 3
		add_child(fx)
	elif fx.z_index <= z_index:
		fx.z_index = z_index + 3
	fx.set("source", self)

func _setup_renderer() -> void:
	var quad := QuadMesh.new()
	var sprite := preload("res://goblin.png")
	quad.size = Vector2(sprite_width, sprite_width * float(sprite.get_height()) / float(sprite.get_width()))
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_2D
	batch.use_colors = true
	batch.use_custom_data = false
	batch.mesh = quad
	batch.instance_count = MAX_GOBLINS
	batch.custom_aabb = AABB(Vector3(0, 0, -10), Vector3(navigation.map_size.x, navigation.map_size.y, 20))
	batch.visible_instance_count = 0
	multimesh = batch
	texture = sprite
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	# Tank Orcs use a dedicated armored sprite batch. Their slots in the base
	# Goblin batch are transparent, preserving the shared simulation arrays.
	var tank_definition := Units.get_definition(Units.TANK_ORC)
	var tank_texture_path := str(tank_definition.get("texture_path", "res://tank_orc.png"))
	var tank_sprite := load(tank_texture_path) as Texture2D
	if tank_sprite != null:
		var tank_quad := QuadMesh.new()
		tank_quad.size = Vector2(sprite_width, sprite_width * float(tank_sprite.get_height()) / float(tank_sprite.get_width()))
		tank_multimesh = MultiMesh.new()
		tank_multimesh.transform_format = MultiMesh.TRANSFORM_2D
		tank_multimesh.use_colors = true
		tank_multimesh.use_custom_data = false
		tank_multimesh.mesh = tank_quad
		tank_multimesh.instance_count = MAX_GOBLINS
		tank_multimesh.custom_aabb = batch.custom_aabb
		tank_multimesh.visible_instance_count = 0
		tank_renderer = MultiMeshInstance2D.new()
		tank_renderer.name = "TankOrcRenderer"
		tank_renderer.multimesh = tank_multimesh
		tank_renderer.texture = tank_sprite
		tank_renderer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tank_renderer.z_index = z_index
		add_child(tank_renderer)

	# Goblin Archers use their own small sprite batch but remain in the same
	# packed-array simulation as every other Goblin unit.
	var archer_definition := Units.get_definition(Units.GOBLIN_ARCHER)
	var archer_texture_path := str(archer_definition.get("texture_path", "res://goblin_archer.png"))
	var archer_sprite := load(archer_texture_path) as Texture2D
	if archer_sprite != null:
		var archer_quad := QuadMesh.new()
		archer_quad.size = Vector2(sprite_width, sprite_width * float(archer_sprite.get_height()) / float(archer_sprite.get_width()))
		archer_multimesh = MultiMesh.new()
		archer_multimesh.transform_format = MultiMesh.TRANSFORM_2D
		archer_multimesh.use_colors = true
		archer_multimesh.use_custom_data = false
		archer_multimesh.mesh = archer_quad
		archer_multimesh.instance_count = MAX_GOBLINS
		archer_multimesh.custom_aabb = batch.custom_aabb
		archer_multimesh.visible_instance_count = 0
		archer_renderer = MultiMeshInstance2D.new()
		archer_renderer.name = "GoblinArcherRenderer"
		archer_renderer.multimesh = archer_multimesh
		archer_renderer.texture = archer_sprite
		archer_renderer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		archer_renderer.z_index = z_index
		add_child(archer_renderer)

func clear_swarm() -> void:
	running = false
	victory_rush_active = false
	victory_rush_time = 0.0
	victory_rush_bonus_count = 0
	count = 0
	spawned = 0
	credit = 0.0
	spawn_slot = 0
	sim_time = 0.0
	tick = 0
	limit_scale = 1.0
	had_blockers = false
	rush_time = 0.0
	frenzy_time = 0.0
	banner_time = 0.0
	banner_duration = 0.0
	rush_multiplier = 1.65
	frenzy_multiplier = 2.0
	uid_to_index.clear()
	human_attack_cooldowns.fill(0.0)
	next_uid = 1
	hash_heads.fill(-1)
	acc_density.fill(0)
	acc_vx.fill(0.0)
	acc_vy.fill(0.0)
	field_density.fill(0)
	fluid_force.fill(Vector2.ZERO)
	active_cells.clear()
	multimesh.visible_instance_count = 0
	if tank_multimesh != null:
		tank_multimesh.visible_instance_count = 0
	if archer_multimesh != null:
		archer_multimesh.visible_instance_count = 0
	sapper_count = 0
	sapper_fusing_count = 0
	pending_sapper_spawns = 0
	pending_archer_spawns = 0
	total_sapper_spawn_target = 0
	total_archer_spawn_target = 0
	goblin_spawned_count = 0
	goblin_spawn_target = 0
	sappers_spawned_count = 0
	sapper_spawn_timer = 0.0
	archer_spawn_timer = 0.0
	archers_spawned_count = 0
	pending_sapper_explosions.clear()
	processing_sapper_explosions = false
	sim_ms = 0.0
	rally_state.fill(0)
	_clear_warboss()
	if navigation != null:
		navigation.clear_rally_field()
		navigation.clear_commit_field()
	if fx != null:
		fx.queue_redraw()

func start_raid(amount: int, speed_multiplier: float = 1.0, extra_health: int = 0, bite: int = 0, composition: Dictionary = {}) -> void:
	clear_swarm()
	target = clampi(amount, 1, MAX_GOBLINS)
	speed_bonus = speed_multiplier
	hide_bonus = extra_health
	bite_bonus = bite
	ball_radius = 5.5
	diameter = ball_radius * 2.0
	warboss_max_hp = WARBOSS_MAX_HP
	rally_state.fill(0)
	_clear_warboss()
	running = true
	# Tanks start with the opening formation. Archers join after the first
	# screen of Goblins, then Sappers trail later; this is the default order until
	# player-controlled deployment scheduling gets its own slice.
	var pre_spawned := 0
	pending_sapper_spawns = clampi(int(composition.get(Units.SAPPER, 0)), 0, target)
	pending_archer_spawns = clampi(int(composition.get(Units.GOBLIN_ARCHER, 0)), 0, target - pending_sapper_spawns)
	for unit_key in composition:
		var unit_id := int(unit_key)
		if unit_id == Units.GOBLIN or unit_id == Units.SAPPER or unit_id == Units.GOBLIN_ARCHER or not Units.has_definition(unit_id):
			continue
		var definition := Units.get_definition(unit_id)
		var radius := maxf(1.0, float(definition.get("collision_radius", ball_radius)))
		var requested := clampi(int(composition[unit_key]), 0, target - pre_spawned - pending_sapper_spawns - pending_archer_spawns)
		for k in range(requested):
			var spawn_point := _find_reinforce_spot(navigation.spawn_position, k, radius)
			if spawn_point == Vector2.INF:
				break
			if _append_unit(spawn_point, unit_id) >= 0:
				pre_spawned += 1
	pending_sapper_spawns = mini(pending_sapper_spawns, target - pre_spawned)
	pending_archer_spawns = mini(pending_archer_spawns, target - pre_spawned - pending_sapper_spawns)
	total_sapper_spawn_target = pending_sapper_spawns
	total_archer_spawn_target = pending_archer_spawns
	goblin_spawn_target = maxi(0, target - pre_spawned - pending_sapper_spawns - pending_archer_spawns)
	spawned = pre_spawned

func stop_raid() -> void:
	running = false
	victory_rush_active = false
	victory_rush_time = 0.0
	victory_rush_bonus_count = 0
	rush_time = 0.0
	frenzy_time = 0.0
	banner_time = 0.0
	_clear_warboss()
	if navigation != null:
		navigation.clear_rally_field()
		navigation.clear_commit_field()
	if count > 0:
		_upload_swarm(1.0)
	if fx != null:
		fx.queue_redraw()

func activate_rush(duration: float, multiplier: float) -> void:
	rush_multiplier = maxf(1.0, multiplier)
	rush_time = maxf(rush_time, duration)

func activate_frenzy(duration: float, multiplier: float) -> void:
	frenzy_multiplier = maxf(1.0, multiplier)
	frenzy_time = maxf(frenzy_time, duration)


## Keeps the surviving horde moving briefly after the Gate falls, then signals
## the same victory transition used by the GPU backend.
func start_victory_rush(duration: float = 3.0) -> void:
	if not running or victory_rush_active:
		return
	victory_rush_active = true
	victory_rush_time = maxf(0.5, duration)
	victory_rush_bonus_count = count

func is_victory_rush_active() -> bool:
	return victory_rush_active

func _update_victory_rush(delta: float) -> void:
	if not victory_rush_active:
		return
	victory_rush_time -= delta
	if victory_rush_time <= 0.0:
		victory_rush_active = false
		victory_rush_time = 0.0
		running = false
		victory_rush_ended.emit(victory_rush_bonus_count)

func place_banner(point: Vector2, duration: float, radius: float = 190.0) -> void:
	if not running:
		return
	banner_pos = point
	banner_duration = maxf(0.1, duration)
	banner_time = banner_duration
	banner_radius = maxf(40.0, radius)
	rally_state.fill(0)
	if navigation != null:
		navigation.build_rally_field(point)
	if fx != null:
		fx.queue_redraw()

func reinforce(amount: int, point: Vector2 = Vector2.INF) -> int:
	if not running or amount <= 0:
		return 0
	if point == Vector2.INF:
		target = mini(MAX_GOBLINS, target + amount)
		return 0
	var placed := 0
	for k in range(amount):
		if count >= MAX_GOBLINS:
			break
		var p := _find_reinforce_spot(point, k)
		if p == Vector2.INF:
			break
		_append_goblin(p)
		placed += 1
	spawned = mini(MAX_GOBLINS, spawned + placed)
	target = mini(MAX_GOBLINS, target + placed)
	return placed

func summon_warboss(point: Vector2, duration: float, radius: float = WARBOSS_RADIUS) -> void:
	if not running:
		return
	warboss_pos = point
	prev_warboss_pos = point
	var flow: Vector2 = navigation.flow_at(point) if navigation != null else Vector2.RIGHT
	warboss_facing = flow.normalized() if flow.length_squared() > 0.01 else Vector2.RIGHT
	warboss_max_hp = WARBOSS_MAX_HP
	warboss_hp = WARBOSS_MAX_HP
	warboss_duration = maxf(0.5, duration)
	warboss_time = warboss_duration
	warboss_radius = maxf(80.0, radius)
	warboss_swing = 0.0
	warboss_swing_dir = warboss_facing
	warboss_smash_timer = 0.0
	warboss_active = true
	if fx != null:
		fx.queue_redraw()

func trigger_warboss_swing(aim: Vector2) -> void:
	if not warboss_active:
		return
	warboss_swing = 0.28
	if aim.length_squared() > 0.01:
		warboss_swing_dir = aim.normalized()
		warboss_facing = warboss_swing_dir

func damage_warboss(amount: float) -> void:
	if not warboss_active or amount <= 0.0:
		return
	warboss_hp = maxf(0.0, warboss_hp - amount)
	if warboss_hp <= 0.0:
		end_warboss(true)

func end_warboss(fell: bool = false) -> void:
	if not warboss_active:
		return
	_clear_warboss()
	if fx != null:
		fx.queue_redraw()
	warboss_ended.emit(fell)

func _clear_warboss() -> void:
	warboss_active = false
	warboss_hp = 0.0
	warboss_time = 0.0
	warboss_duration = 0.0
	warboss_swing = 0.0
	warboss_smash_timer = 0.0

func _move_warboss(pos: Vector2, motion: Vector2, radius: float) -> Vector2:
	var current := pos
	var rem := motion
	var geom: Geometry = navigation.geometry
	var r2 := radius * radius

	for iter in range(3):
		if rem.length_squared() < 0.0001:
			break
		var next := current + rem
		var hit_normal := Vector2.ZERO
		var hit_overlap := 0.0

		if navigation.blocked:
			var to_block := next - navigation.block_center
			var min_dist := navigation.block_radius + radius
			var d2 := to_block.length_squared()
			if d2 < min_dist * min_dist:
				var d := sqrt(d2)
				var n := to_block / d if d > 0.001 else Vector2.RIGHT
				hit_normal = n
				hit_overlap = min_dist - d

		var b_margin := radius + 4.0
		var bx0 := floori((next.x - b_margin) / Geometry.BUCKET)
		var bx1 := floori((next.x + b_margin) / Geometry.BUCKET)
		var by0 := floori((next.y - b_margin) / Geometry.BUCKET)
		var by1 := floori((next.y + b_margin) / Geometry.BUCKET)
		for by in range(by0, by1 + 1):
			for bx in range(bx0, bx1 + 1):
				var bucket = geom.buckets.get(Vector2i(bx, by))
				if bucket == null:
					continue
				for segment in bucket:
					var a: Vector2 = segment[0]
					var d_seg: Vector2 = segment[1] - a
					var seg_len_sq := maxf(d_seg.length_squared(), 0.00001)
					var t := clampf((next - a).dot(d_seg) / seg_len_sq, 0.0, 1.0)
					var q: Vector2 = a + d_seg * t
					var diff := next - q
					var d_sq := diff.length_squared()
					if d_sq < r2:
						var dist := sqrt(d_sq)
						var overlap := radius - dist
						if overlap > hit_overlap:
							hit_overlap = overlap
							hit_normal = diff / dist if dist > 0.001 else Vector2(-d_seg.y, d_seg.x).normalized()

		if hit_normal == Vector2.ZERO:
			current = next
			break

		current = next + hit_normal * (hit_overlap + 0.15)
		var v_dot := rem.dot(hit_normal)
		if v_dot < 0.0:
			rem -= hit_normal * v_dot
		else:
			break

	if not geom.contains(current):
		current = navigation.relocate(current)

	return current

func relocate_after_blockage() -> void:
	for i in range(count):
		var unit_radius := collision_radii[i]
		if navigation._safe(positions[i], unit_radius):
			continue
		var origin := positions[i]
		var radial := origin - navigation.block_center
		if radial.length_squared() < 0.01:
			radial = Vector2.RIGHT.rotated(float(i % 16) * TAU / 16.0)
		var direction := radial.normalized()
		var found := false
		for turn in [0.0, 0.25, -0.25, 0.5, -0.5, 0.8, -0.8, 1.2, -1.2, 1.7, -1.7, PI]:
			var candidate: Vector2 = navigation.block_center + direction.rotated(turn) * (navigation.block_radius + unit_radius + 0.6)
			if navigation._safe(candidate, unit_radius):
				positions[i] = candidate
				found = true
				break
		if not found:
			positions[i] = navigation.relocate(origin)
		previous[i] = positions[i]
		velocities[i] = Vector2.ZERO
	_rebuild_hash()

func _write_instance_color(i: int) -> void:
	var tint: Color = tints[i]
	var base := i * 12
	instance_buffer[base + 8] = tint.r
	instance_buffer[base + 9] = tint.g
	instance_buffer[base + 10] = tint.b
	var use_special_batch := (visual_ids[i] == Units.VISUAL_TANK_ORC and tank_multimesh != null) or (visual_ids[i] == Units.VISUAL_GOBLIN_ARCHER and archer_multimesh != null)
	instance_buffer[base + 11] = 0.0 if use_special_batch else 1.0

func _append_goblin(p: Vector2) -> void:
	_append_unit(p, Units.GOBLIN)

## Spawns a registered unit at a safe point during an active raid.
## Returns its stable UID, or -1 when the ID, position, or capacity is invalid.
func spawn_unit(unit_type_id: int, point: Vector2) -> int:
	if not running or count >= MAX_GOBLINS:
		return -1
	var definition := Units.get_definition(unit_type_id)
	if definition.is_empty():
		return -1
	var radius := maxf(1.0, float(definition.get("collision_radius", ball_radius)))
	if not navigation._safe(point, radius) or not _spawn_clear(point, radius):
		return -1
	var uid := _append_unit(point, unit_type_id)
	if uid >= 0:
		spawned = mini(MAX_GOBLINS, spawned + 1)
		target = mini(MAX_GOBLINS, target + 1)
	return uid

func _append_unit(p: Vector2, unit_type_id: int) -> int:
	if count >= MAX_GOBLINS:
		return -1
	var definition := Units.get_definition(unit_type_id)
	if definition.is_empty():
		return -1
	var uid := next_uid
	next_uid += 1
	var i := count
	unit_types[i] = unit_type_id
	human_attack_cooldowns[i] = 0.0
	unit_traits[i] = int(definition.get("traits", Units.TRAIT_NONE))
	visual_ids[i] = int(definition.get("visual_id", 0))
	sapper_targets[i] = Vector2.INF
	sapper_scan_timers[i] = 0.0
	sapper_fuse_timers[i] = 0.0
	sapper_fusing[i] = 0
	archer_targets[i] = Vector2.INF
	archer_scan_timers[i] = fmod(float(i * 13 + 7) * 0.037, ARCHER_SCAN_INTERVAL)
	archer_attack_cooldowns[i] = randf_range(0.15, 0.7)
	if unit_type_id == Units.SAPPER:
		sapper_count += 1
	collision_radii[i] = maxf(1.0, float(definition.get("collision_radius", ball_radius)))
	aggro_weights[i] = maxf(0.0, float(definition.get("aggro_weight", 1.0)))
	uids[i] = uid
	uid_to_index[uid] = i
	tints[i] = _goblin_tint(visual_ids[i])
	var visual_scale := maxf(0.5, float(definition.get("visual_scale", 1.0)))
	size_jitter[i] = visual_scale * visual_rng.randf_range(0.94, 1.06)
	_write_instance_color(i)
	max_health[i] = maxf(0.01, float(definition.get("max_health", 1.0)) + float(hide_bonus))
	health[i] = max_health[i]
	gate_damages[i] = maxf(0.0, float(definition.get("gate_damage", 1.0)) + float(bite_bonus))
	combat_damages[i] = maxf(0.0, float(definition.get("combat_damage", 1.0)))
	knockback[i] = Vector2.ZERO
	wander_phase[i] = rng.randf_range(0.0, TAU)
	wander_speed[i] = rng.randf_range(0.8, 2.2)
	positions[i] = p
	previous[i] = p
	var flow0: Vector2 = navigation.flow_at(p)
	var initial_facing := flow0.normalized()
	if initial_facing.length_squared() < 0.01:
		initial_facing = Vector2.RIGHT
	facings[i] = initial_facing
	previous_facings[i] = initial_facing
	flow_cache[i] = flow0
	rally_cache[i] = Vector2.ZERO
	cushion_cache[i] = Vector2.ZERO
	engage_cache[i] = Vector2.INF
	velocities[i] = Vector2.ZERO
	var min_speed := maxf(0.0, float(definition.get("move_speed_min", 88.0)))
	var max_speed := maxf(min_speed, float(definition.get("move_speed_max", min_speed)))
	speeds[i] = rng.randf_range(min_speed, max_speed) * speed_bonus
	rally_state[i] = 0
	_hash_insert(i, p)
	count += 1
	return uid

func _find_reinforce_spot(center: Vector2, k: int, unit_radius: float = -1.0) -> Vector2:
	var radius_check := ball_radius if unit_radius < 0.0 else maxf(1.0, unit_radius)
	for ring in range(18):
		var radius := 12.0 * float(ring)
		var slots := 1 if ring == 0 else maxi(6, int(TAU * radius / 12.0))
		var start_index := (k * 7) % slots
		for step in range(slots):
			var idx := (start_index + step) % slots
			var angle := TAU * float(idx) / float(slots) + float(ring) * 0.4
			var cand := center + Vector2.RIGHT.rotated(angle) * radius
			if navigation._safe(cand, radius_check) and navigation.flow_at(cand).length_squared() > 0.1 and _spawn_clear(cand, radius_check):
				return cand
	for ring in range(1, 10):
		var radius := 8.0 * float(ring)
		var angle := TAU * float((k * 13 + ring) % 16) / 16.0
		var cand := center + Vector2.RIGHT.rotated(angle) * radius
		if navigation._safe(cand, radius_check) and _spawn_clear(cand, radius_check):
			return cand
	var relocated := navigation.relocate(center)
	if navigation._safe(relocated, radius_check) and _spawn_clear(relocated, radius_check):
		return relocated
	return Vector2.INF

func _build_fluid_field() -> void:
	fluid_force.fill(Vector2.ZERO)
	field_density.fill(0)
	var fc := fluid_cols
	var fr := fluid_rows
	var push_w := density_push
	var align_w := alignment_weight
	for c in active_cells:
		var cx := c % fc
		var cy := int(c / fc)
		var d := acc_density[c]
		field_density[c] = d
		var f := Vector2.ZERO
		if push_w > 0.0:
			var d_l := acc_density[c - 1] if cx > 0 else d
			var d_r := acc_density[c + 1] if cx < fc - 1 else d
			var d_u := acc_density[c - fc] if cy > 0 else d
			var d_d := acc_density[c + fc] if cy < fr - 1 else d
			f = Vector2(clampf(float(d_l - d_r) * 0.25, -1.0, 1.0), clampf(float(d_u - d_d) * 0.25, -1.0, 1.0)) * push_w
		if align_w > 0.0 and d > 1:
			var avg := Vector2(acc_vx[c], acc_vy[c]) / float(d)
			if avg.length_squared() > 1.0:
				f += avg.normalized() * align_w
		fluid_force[c] = f
	acc_density.fill(0)
	acc_vx.fill(0.0)
	acc_vy.fill(0.0)
	active_cells.clear()

func _physics_process(delta: float) -> void:
	if not running:
		return
	sim_time += delta
	tick += 1
	var nav := navigation
	rush_time = maxf(0.0, rush_time - delta)
	frenzy_time = maxf(0.0, frenzy_time - delta)
	var had_banner := banner_time > 0.0
	banner_time = maxf(0.0, banner_time - delta)
	if had_banner and banner_time <= 0.0:
		for r in range(count):
			if rally_state[r] == 1:
				rally_state[r] = 0
		nav.clear_rally_field()
		if fx != null:
			fx.queue_redraw()
	var rush := rush_multiplier if rush_time > 0.0 else 1.0
	var frenzy := _frenzy_scale()
	var start := Time.get_ticks_usec()
	_build_fluid_field()
	var spawn_rate := 220.0 if target >= 1000 else 48.0
	credit = minf(credit + delta * spawn_rate, 4.0)
	sapper_spawn_timer = maxf(0.0, sapper_spawn_timer - delta)
	archer_spawn_timer = maxf(0.0, archer_spawn_timer - delta)
	while credit >= 1.0 and spawned < target:
		var archer_due := pending_archer_spawns > 0 and (_should_spawn_archer_now() or goblin_spawned_count >= goblin_spawn_target)
		if archer_due and archer_spawn_timer <= 0.0:
			var archer_radius := float(Units.get_definition(Units.GOBLIN_ARCHER).get("collision_radius", ball_radius))
			var archer_point := _find_reinforce_spot(nav.spawn_position, archers_spawned_count + 31, archer_radius)
			if archer_point == Vector2.INF:
				break
			if _append_unit(archer_point, Units.GOBLIN_ARCHER) < 0:
				break
			pending_archer_spawns -= 1
			archers_spawned_count += 1
			archer_spawn_timer = ARCHER_SPAWN_INTERVAL
			spawned += 1
			credit -= 1.0
			continue
		if archer_due:
			break
		var sapper_due := pending_sapper_spawns > 0 and (_should_spawn_sapper_now() or goblin_spawned_count >= goblin_spawn_target)
		if sapper_due and sapper_spawn_timer <= 0.0:
			# Even an all-Sapper roster enters in a staggered line, never as one
			# clump that can all be caught by the same opening tower volley.
			var sapper_point := _find_sapper_spawn_spot(nav.spawn_position, sappers_spawned_count)
			if sapper_point == Vector2.INF:
				break
			if _append_unit(sapper_point, Units.SAPPER) < 0:
				break
			pending_sapper_spawns -= 1
			sappers_spawned_count += 1
			sapper_spawn_timer = SAPPER_SPAWN_INTERVAL
			spawned += 1
			credit -= 1.0
			continue
		if goblin_spawned_count >= goblin_spawn_target:
			# The remaining specialists are waiting for their staggered spawn timers.
			break
		var p := _find_spawn()
		if p == Vector2.INF:
			break
		credit -= 1.0
		spawned += 1
		goblin_spawned_count += 1
		_append_goblin(p)

	var boss_gate_damage := 0.0
	if warboss_active:
		prev_warboss_pos = warboss_pos
		warboss_time = maxf(0.0, warboss_time - delta)
		warboss_swing = maxf(0.0, warboss_swing - delta)
		if warboss_time <= 0.0:
			end_warboss(false)
		else:
			var boss_flow := nav.flow_at(warboss_pos)
			if boss_flow.length_squared() < 0.01:
				boss_flow = (nav.gate_position - warboss_pos).normalized()

			var boss_step := boss_flow.normalized() * WARBOSS_SPEED * delta
			warboss_pos = _move_warboss(warboss_pos, boss_step, WARBOSS_HIT_RADIUS)

			var moved := warboss_pos - prev_warboss_pos
			if warboss_swing <= 0.0 and moved.length_squared() > 0.01:
				warboss_facing = warboss_facing.lerp(moved.normalized(), minf(1.0, 10.0 * delta)).normalized()

			var gate_pos := nav.gate_position
			if absf(warboss_pos.y - gate_pos.y) <= nav.gate_half_width + 12.0 and warboss_pos.x > gate_pos.x - 26.0:
				warboss_pos.x = gate_pos.x - 26.0
			if warboss_pos.x >= gate_pos.x - 27.0 and absf(warboss_pos.y - gate_pos.y) <= nav.gate_half_width + 12.0:
				warboss_smash_timer += delta
				if warboss_smash_timer >= WARBOSS_SMASH_INTERVAL:
					warboss_smash_timer -= WARBOSS_SMASH_INTERVAL
					boss_gate_damage += 1
					trigger_warboss_swing(Vector2.RIGHT)

	var hits := 0
	var damage := boss_gate_damage
	var has_blockers := not nav.blocker_items.is_empty()
	if had_blockers and not has_blockers:
		engage_cache.fill(Vector2.INF)
	had_blockers = has_blockers
	var banner_sq := banner_radius * banner_radius
	var arrive_sq := ARRIVE_RADIUS * ARRIVE_RADIUS
	var boss_radius_sq := warboss_radius * warboss_radius
	var gate_x := nav.gate_position.x
	var gate_y := nav.gate_position.y
	var gate_half := nav.gate_half_width
	var has_commit := not nav.commit_samples.is_empty()
	var geom: Geometry = nav.geometry
	var smask: PackedByteArray = geom.safe_mask
	var mw: int = geom.mask_size.x
	var mh: int = geom.mask_size.y
	var fc := fluid_cols
	var fr := fluid_rows
	var inv_fluid := 1.0 / FLUID_CELL
	var k_vel := 1.0 - exp(-momentum * delta)
	var turn_t := minf(1.0, 10.0 * delta)
	var wall_on := wall_cushion > 0.0
	var swarm_global := get_global_transform()
	var swarm_identity := swarm_global.is_equal_approx(Transform2D.IDENTITY)
	var human_running: bool = human_army != null and is_instance_valid(human_army) and human_army.running and human_army.count > 0
	if human_running:
		var has_human_combatant := false
		for unit_index in range(count):
			if (unit_traits[unit_index] & Units.TRAIT_ENGAGES_HUMANS) != 0:
				has_human_combatant = true
				break
		human_running = has_human_combatant
	var human_near := PackedByteArray()
	var human_cols := 0
	var human_rows := 0
	var human_cell_inv := 1.0 / 32.0
	var human_identity := true
	if human_running:
		var map_extent: Vector2 = Vector2(nav.map_size)
		human_cols = maxi(1, ceili(map_extent.x * human_cell_inv))
		human_rows = maxi(1, ceili(map_extent.y * human_cell_inv))
		human_near.resize(human_cols * human_rows)
		human_near.fill(0)
		human_identity = human_army.global_transform.is_equal_approx(Transform2D.IDENTITY)
		var human_xform := Transform2D.IDENTITY
		if not swarm_identity or not human_identity:
			human_xform = swarm_global.affine_inverse() * human_army.global_transform
		var human_count: int = human_army.count
		var human_positions: PackedVector2Array = human_army.positions
		var human_alive: PackedByteArray = human_army.alive
		for j in range(human_count):
			if human_alive[j] == 0:
				continue
			var hp: Vector2 = human_positions[j]
			if not swarm_identity or not human_identity:
				hp = human_xform * hp
			var hx := clampi(int(hp.x * human_cell_inv), 0, human_cols - 1)
			var hy := clampi(int(hp.y * human_cell_inv), 0, human_rows - 1)
			for yy in range(maxi(0, hy - 1), mini(human_rows, hy + 2)):
				var row_base := yy * human_cols
				for xx in range(maxi(0, hx - 1), mini(human_cols, hx + 2)):
					human_near[row_base + xx] = 1
	var i := 0
	while i < count:
		var p := positions[i]
		var unit_radius := collision_radii[i]
		if p.x >= gate_x - 17.0 and absf(p.y - gate_y) <= gate_half:
			hits += 1
			damage += gate_damages[i] * frenzy
			if (unit_traits[i] & Units.TRAIT_EXPLODES_ON_DEATH) != 0:
				pending_sapper_explosions.append(p)
				fallen.emit(PackedVector2Array([p]))
			_remove_at(i)
			continue
		previous[i] = p
		var old_facing := facings[i]
		previous_facings[i] = old_facing
		var slow := ((i + tick) % FLOW_STRIDE) == 0
		var state := int(rally_state[i])

		if slow and not nav.safe_fast(p, unit_radius):
			p = nav.eject_from_blockers(p, unit_radius)
			if not geom.contains(p):
				p = nav.relocate(p)
		var p0 := p
		var flow: Vector2
		if slow:
			flow = nav.commit_flow_at(p) if (state == 2 and has_commit) else nav.flow_at(p)
			flow_cache[i] = flow
			if state == 1 and banner_time > 0.0:
				rally_cache[i] = nav.rally_flow_at(p)
			if wall_on:
				var mx := clampi(int(p.x * 0.5), 0, mw - 1)
				var my := clampi(int(p.y * 0.5), 0, mh - 1)
				var m_l := int(smask[my * mw + maxi(0, mx - 5)])
				var m_r := int(smask[my * mw + mini(mw - 1, mx + 5)])
				var m_u := int(smask[maxi(0, my - 5) * mw + mx])
				var m_d := int(smask[mini(mh - 1, my + 5) * mw + mx])
				cushion_cache[i] = Vector2(float(m_r - m_l), float(m_d - m_u)) * wall_cushion
			if has_blockers:
				engage_cache[i] = nav.blocker_engage(p) if Units.can_engage_wardens(unit_types[i]) else Vector2.INF
		else:
			flow = flow_cache[i]

		var is_sapper := unit_types[i] == Units.SAPPER
		var sapper_target := Vector2.INF
		var sapper_holding := false
		if is_sapper:
			sapper_scan_timers[i] -= delta
			if sapper_scan_timers[i] <= 0.0:
				sapper_scan_timers[i] = SAPPER_SCAN_INTERVAL
				var new_target := Vector2.INF
				if defenses != null and is_instance_valid(defenses) and defenses.has_method("nearest_sapper_target"):
					# The selector itself only returns map-bounded, safe approach points
					# with a clear route segment, so no duplicate geometry scan is needed.
					var target_world: Vector2 = defenses.call("nearest_sapper_target", to_global(p))
					new_target = to_local(target_world) if target_world != Vector2.INF else Vector2.INF
				sapper_targets[i] = new_target
			sapper_target = sapper_targets[i]
			# No valid target means keep marching on the normal flow field. Never
			# hold position because an off-map or unreachable tower was selected.
			if sapper_fusing[i] == 0 and sapper_target != Vector2.INF and p.distance_squared_to(sapper_target) <= SAPPER_FUSE_START_RADIUS * SAPPER_FUSE_START_RADIUS:
				sapper_fusing[i] = 1
				sapper_fusing_count += 1
				sapper_fuse_timers[i] = SAPPER_FUSE_DURATION
			if sapper_fusing[i] != 0:
				sapper_fuse_timers[i] = maxf(0.0, sapper_fuse_timers[i] - delta)
				if sapper_fuse_timers[i] <= 0.0:
					pending_sapper_explosions.append(p)
					_remove_at(i)
					fallen.emit(PackedVector2Array([p]))
					continue
				if sapper_target == Vector2.INF or p.distance_squared_to(sapper_target) <= SAPPER_APPROACH_STOP_DISTANCE * SAPPER_APPROACH_STOP_DISTANCE:
					sapper_holding = true

		var is_archer := unit_types[i] == Units.GOBLIN_ARCHER
		var archer_target := Vector2.INF
		var archer_holding := false
		if is_archer:
			archer_scan_timers[i] = maxf(0.0, archer_scan_timers[i] - delta)
			archer_attack_cooldowns[i] = maxf(0.0, archer_attack_cooldowns[i] - delta)
			if archer_scan_timers[i] <= 0.0:
				archer_scan_timers[i] = ARCHER_SCAN_INTERVAL
				if defenses != null and is_instance_valid(defenses):
					var target_world := Vector2.INF
					if defenses.has_method("nearest_archer_target"):
						target_world = defenses.call("nearest_archer_target", to_global(p), ARCHER_RANGE)
					elif defenses.has_method("nearest_archer_tower"):
						target_world = defenses.call("nearest_archer_tower", to_global(p), ARCHER_RANGE)
					archer_targets[i] = to_local(target_world) if target_world != Vector2.INF else Vector2.INF
			archer_target = archer_targets[i]
			if archer_target != Vector2.INF and p.distance_squared_to(archer_target) <= ARCHER_RANGE * ARCHER_RANGE:
				archer_holding = true
				if archer_attack_cooldowns[i] <= 0.0 and defenses != null and is_instance_valid(defenses) and defenses.has_method("goblin_archer_shot"):
					defenses.call("goblin_archer_shot", to_global(p), to_global(archer_target), ARCHER_DAMAGE)
					archer_attack_cooldowns[i] = ARCHER_ATTACK_INTERVAL

		var heading := flow
		var redirected := false
		if banner_time > 0.0 and (unit_traits[i] & Units.TRAIT_IGNORE_BANNER) == 0:
			if state == 0 and p.distance_squared_to(banner_pos) <= banner_sq:
				rally_state[i] = 1
				state = 1
				rally_cache[i] = nav.rally_flow_at(p)
			if state == 1:
				var to_banner := banner_pos - p
				var bd2 := to_banner.length_squared()
				if bd2 <= arrive_sq:
					rally_state[i] = 2
					if has_commit:
						flow = nav.commit_flow_at(p)
						flow_cache[i] = flow
						heading = flow
				else:
					var rdir := rally_cache[i]
					if rdir.length_squared() < 0.01:
						rdir = to_banner / sqrt(bd2)
					heading = rdir
					redirected = true
		if not redirected and warboss_active and not is_sapper:
			var near_gate := p.x >= gate_x - 85.0 and absf(p.y - gate_y) <= gate_half + 20.0
			if not near_gate:
				var to_boss := warboss_pos - p
				var boss_d2 := to_boss.length_squared()
				if boss_d2 <= boss_radius_sq and boss_d2 > 0.01:
					var boss_dist := sqrt(boss_d2)
					var radial := to_boss / boss_dist
					var tangent := radial.orthogonal()
					var radial_err := clampf((boss_dist - WARBOSS_RING) / WARBOSS_RING, -1.0, 1.0)
					var orbit := flow.normalized() * 0.35 + tangent * 0.85 + radial * (radial_err * 0.65)
					if orbit.length_squared() > 0.0001:
						heading = orbit.normalized()
						redirected = true

		if is_sapper:
			if sapper_target != Vector2.INF and not sapper_holding:
				var to_target := sapper_target - p
				if to_target.length_squared() > 0.01:
					heading = to_target.normalized()
					redirected = true
			elif sapper_fusing[i] != 0:
				heading = Vector2.ZERO
				redirected = true
		if archer_holding:
			heading = Vector2.ZERO
			redirected = true

		var fighting_human := false
		if human_running and (unit_traits[i] & Units.TRAIT_ENGAGES_HUMANS) != 0:
			if human_attack_cooldowns[i] > 0.0:
				human_attack_cooldowns[i] = maxf(0.0, human_attack_cooldowns[i] - delta)
			var hcx := clampi(int(p.x * human_cell_inv), 0, human_cols - 1)
			var hcy := clampi(int(p.y * human_cell_inv), 0, human_rows - 1)
			if human_near[hcy * human_cols + hcx] != 0:
				var p_world: Vector2 = p if swarm_identity else swarm_global * p
				var human_center: Vector2 = p_world if human_identity else human_army.to_local(p_world)
				var human_uid: int = human_army.nearest_uid_in_radius(human_center, 23.0)
				if human_uid >= 0:
					var human_point: Vector2 = human_army.unit_position(human_uid)
					if human_point != Vector2.INF:
						if not human_identity:
							human_point = human_army.to_global(human_point)
						if p_world.distance_squared_to(human_point) <= 23.0 * 23.0:
							fighting_human = true
							heading = Vector2.ZERO
							redirected = true
							if human_attack_cooldowns[i] <= 0.0:
								human_army.damage_uid(human_uid, combat_damages[i])
								human_attack_cooldowns[i] = 0.82

		var wave := sin(sim_time * wander_speed[i] + wander_phase[i])
		var steer := heading
		if not redirected:
			steer += Vector2(-flow.y, flow.x) * (wave * wander_strength)

		var gx := p.x * inv_fluid - 0.5
		var gy := p.y * inv_fluid - 0.5
		var gx0 := floori(gx)
		var gy0 := floori(gy)
		var tx := gx - float(gx0)
		var ty := gy - float(gy0)
		var x0 := clampi(gx0, 0, fc - 1)
		var x1 := clampi(gx0 + 1, 0, fc - 1)
		var y0 := clampi(gy0, 0, fr - 1)
		var y1 := clampi(gy0 + 1, 0, fr - 1)
		var row0 := y0 * fc
		var row1 := y1 * fc
		var f_top := fluid_force[row0 + x0].lerp(fluid_force[row0 + x1], tx)
		var f_bot := fluid_force[row1 + x0].lerp(fluid_force[row1 + x1], tx)
		if not fighting_human:
			steer += f_top.lerp(f_bot, ty) + cushion_cache[i]
		if steer.length_squared() > 0.01:
			heading = steer.normalized()

		var fidx := clampi(int(p.y * inv_fluid), 0, fr - 1) * fc + clampi(int(p.x * inv_fluid), 0, fc - 1)
		var packed := float(field_density[fidx] - 5)
		var drag := clampf(packed * 0.03, 0.0, 0.25) * crowd_drag if packed > 0.0 else 0.0
		var pace := (1.0 + pace_wave * wave) * (1.0 - drag)
		var desired := heading * (speeds[i] * rush * pace)
		if fighting_human or archer_holding:
			desired = Vector2.ZERO
		if is_sapper and sapper_holding and sapper_fusing[i] != 0:
			desired = Vector2.ZERO
		if has_blockers and not (is_sapper and sapper_fusing[i] != 0) and not archer_holding:
			var knight_pos := engage_cache[i]
			if knight_pos != Vector2.INF:
				var to_knight := knight_pos - p
				if to_knight.length_squared() > 0.01:
					desired = to_knight.normalized() * speeds[i] * rush

		var v0 := velocities[i]
		var v := v0 + (desired - v0) * k_vel
		var kb := knockback[i]
		var next := p + (v + kb) * delta
		knockback[i] = kb.move_toward(Vector2.ZERO, 230.0 * delta)
		var next_safe := nav.safe_fast(next, unit_radius)
		if has_blockers and not next_safe:
			var ejected := nav.eject_from_blockers(next, unit_radius)
			if ejected != next:
				next = ejected
				v *= 0.4
				next_safe = nav.safe_fast(next, unit_radius)
		if next_safe:
			p = next
		else:
			var slid := nav.slide_step(p, next - p, unit_radius, flow)
			if slid != p:
				p = slid
			else:
				v *= 0.5
			knockback[i] *= 0.6
		positions[i] = p
		velocities[i] = v

		var motion := p - p0
		var msq := motion.length_squared()
		if msq > 0.25:
			var mdir := motion / sqrt(msq)
			var nf := old_facing + (mdir - old_facing) * turn_t
			var nl := nf.length_squared()
			facings[i] = nf / sqrt(nl) if nl > 0.0001 else mdir
		elif is_archer and archer_holding and archer_target != Vector2.INF:
			var aim_to_tower := archer_target - p
			if aim_to_tower.length_squared() > 0.01:
				facings[i] = aim_to_tower.normalized()

		if acc_density[fidx] == 0:
			active_cells.append(fidx)
		acc_density[fidx] += 1
		acc_vx[fidx] += v.x
		acc_vy[fidx] += v.y
		i += 1

	_solve_crowd()
	process_pending_sapper_explosions()
	var elapsed := float(Time.get_ticks_usec() - start) / 1000.0
	sim_ms = lerpf(sim_ms, elapsed, 0.15)
	if sim_ms > frame_budget_ms:
		limit_scale = maxf(0.4, limit_scale - 0.04)
	elif sim_ms < frame_budget_ms * 0.65:
		limit_scale = minf(1.0, limit_scale + 0.01)
	if hits > 0 or damage > 0:
		gate_hits.emit(damage, maxi(1, hits))
	if victory_rush_active:
		_update_victory_rush(delta)
	if running and spawned == target and count == 0 and not victory_rush_active:
		running = false
		multimesh.visible_instance_count = 0
		if tank_multimesh != null:
			tank_multimesh.visible_instance_count = 0
		if archer_multimesh != null:
			archer_multimesh.visible_instance_count = 0
		exhausted.emit()

func _should_spawn_archer_now() -> bool:
	if pending_archer_spawns <= 0:
		return false
	if goblin_spawn_target <= 0:
		return true
	# Archers are ranged support: let the front of the Goblin wave establish
	# itself before they enter from the Spawn, then stagger the whole group.
	var start_after := mini(goblin_spawn_target, maxi(6, ceili(float(goblin_spawn_target) * 0.15)))
	var span := maxi(0, goblin_spawn_target - start_after)
	var threshold := start_after
	if total_archer_spawn_target > 0 and span > 0:
		threshold += ceili(float(span) * float(archers_spawned_count + 1) / float(total_archer_spawn_target + 1))
	return goblin_spawned_count >= threshold

func _should_spawn_sapper_now() -> bool:
	if pending_sapper_spawns <= 0:
		return false
	if goblin_spawn_target <= 0:
		return true
	# Let at least the first quarter of the regular wave leave the Spawn before
	# Sappers join. Remaining Sappers are staggered through the rest of the wave.
	var start_after := mini(goblin_spawn_target, maxi(8, ceili(float(goblin_spawn_target) * 0.25)))
	var span := maxi(0, goblin_spawn_target - start_after)
	var threshold := start_after
	if total_sapper_spawn_target > 0 and span > 0:
		threshold += ceili(float(span) * float(sappers_spawned_count + 1) / float(total_sapper_spawn_target + 1))
	return goblin_spawned_count >= threshold

func _find_sapper_spawn_spot(center: Vector2, ordinal: int) -> Vector2:
	var radius_check := maxf(1.0, float(Units.get_definition(Units.SAPPER).get("collision_radius", ball_radius)))
	var flow := navigation.flow_at(center).normalized()
	if flow.length_squared() < 0.01:
		flow = Vector2.RIGHT
	var behind := -flow
	var lateral := behind.orthogonal()
	# Prefer a back line behind the Spawn rather than scattering Sappers ahead
	# of the Goblin stream. Try several lateral slots in deterministic order.
	var side_slots := [-84.0, -64.0, -44.0, -24.0, 24.0, 44.0, 64.0, 84.0, 0.0]
	for row in range(3):
		var back_offset := 24.0 + float(row) * 18.0
		for step in range(side_slots.size()):
			var side_index := (ordinal * 5 + step) % side_slots.size()
			var candidate := center + behind * back_offset + lateral * float(side_slots[side_index])
			if not navigation._safe(candidate, radius_check):
				continue
			if navigation.flow_at(candidate).length_squared() <= 0.1:
				continue
			if not _spawn_clear(candidate, radius_check) or not _sapper_spawn_clear(candidate):
				continue
			return candidate
	# Some maps put their Spawn close to a boundary. Fall back to the nearest
	# safe lateral/radial slots without allowing Sappers to overlap each other.
	for ring in range(2, 20):
		var radius := 12.0 * float(ring)
		var slots := maxi(8, ceili(TAU * radius / SAPPER_SPAWN_SEPARATION))
		for step in range(slots):
			var angle := behind.angle() + TAU * float(step) / float(slots)
			var candidate := center + Vector2.RIGHT.rotated(angle) * radius
			if navigation._safe(candidate, radius_check) and navigation.flow_at(candidate).length_squared() > 0.1 and _spawn_clear(candidate, radius_check) and _sapper_spawn_clear(candidate):
				return candidate
	return _find_reinforce_spot(center, ordinal, radius_check)

func _sapper_spawn_clear(point: Vector2) -> bool:
	var minimum_sq := SAPPER_SPAWN_SEPARATION * SAPPER_SPAWN_SEPARATION
	for i in range(count):
		if unit_types[i] == Units.SAPPER and point.distance_squared_to(positions[i]) < minimum_sq:
			return false
	return true

func _find_spawn() -> Vector2:
	if target >= 1000:
		for attempt in range(32):
			spawn_slot = (spawn_slot + 37) % 117
			var col := spawn_slot % 9
			var row := int(spawn_slot / 9)
			var p := navigation.spawn_position + Vector2(-40.0 + col * 11.3, (row - 6) * 11.3)
			if navigation.safe_fast(p, ball_radius) and navigation.flow_at(p).length_squared() > 0.1 and _spawn_clear(p):
				return p
	else:
		for attempt in range(10):
			var p := navigation.spawn_position + Vector2(rng.randf_range(-26, 26), rng.randf_range(-58, 58))
			if navigation.safe_fast(p, ball_radius) and navigation.flow_at(p).length_squared() > 0.1 and _spawn_clear(p):
				return p
	return Vector2.INF

func _remove_at(i: int) -> void:
	# Unlink both old slots, then relink the compacted unit in its original bucket.
	# This keeps spatial queries valid without a full hash rebuild after every death.
	uid_to_index.erase(uids[i])
	if unit_types[i] == Units.SAPPER:
		sapper_count = maxi(0, sapper_count - 1)
		if sapper_fusing[i] != 0:
			sapper_fusing_count = maxi(0, sapper_fusing_count - 1)
	var last := count - 1
	_hash_unlink(i)
	count = last
	if i >= count:
		return
	_hash_unlink(last)
	uids[i] = uids[last]
	uid_to_index[uids[i]] = i
	positions[i] = positions[last]
	previous[i] = previous[last]
	facings[i] = facings[last]
	previous_facings[i] = previous_facings[last]
	velocities[i] = velocities[last]
	knockback[i] = knockback[last]
	flow_cache[i] = flow_cache[last]
	rally_cache[i] = rally_cache[last]
	cushion_cache[i] = cushion_cache[last]
	engage_cache[i] = engage_cache[last]
	speeds[i] = speeds[last]
	wander_phase[i] = wander_phase[last]
	wander_speed[i] = wander_speed[last]
	tints[i] = tints[last]
	size_jitter[i] = size_jitter[last]
	health[i] = health[last]
	max_health[i] = max_health[last]
	gate_damages[i] = gate_damages[last]
	combat_damages[i] = combat_damages[last]
	unit_types[i] = unit_types[last]
	human_attack_cooldowns[i] = human_attack_cooldowns[last]
	collision_radii[i] = collision_radii[last]
	aggro_weights[i] = aggro_weights[last]
	unit_traits[i] = unit_traits[last]
	visual_ids[i] = visual_ids[last]
	sapper_targets[i] = sapper_targets[last]
	sapper_scan_timers[i] = sapper_scan_timers[last]
	sapper_fuse_timers[i] = sapper_fuse_timers[last]
	sapper_fusing[i] = sapper_fusing[last]
	archer_targets[i] = archer_targets[last]
	archer_scan_timers[i] = archer_scan_timers[last]
	archer_attack_cooldowns[i] = archer_attack_cooldowns[last]
	_write_instance_color(i)
	rally_state[i] = rally_state[last]
	var h := cell_of[last]
	cell_of[i] = h
	hash_next[i] = hash_heads[h]
	hash_heads[h] = i

## Manually detonates all living Sappers. Explosions share the same iterative
## queue as death-triggered blasts, so chain reactions never recurse into removal.
func detonate_sappers() -> int:
	if not running or sapper_count <= 0:
		return 0
	var detonated := 0
	var deaths := PackedVector2Array()
	var i := count - 1
	while i >= 0:
		if unit_types[i] == Units.SAPPER:
			var point := positions[i]
			pending_sapper_explosions.append(point)
			deaths.append(point)
			_remove_at(i)
			detonated += 1
		i -= 1
	if not deaths.is_empty():
		fallen.emit(deaths)
	process_pending_sapper_explosions()
	if fx != null:
		fx.queue_redraw()
	return detonated

func process_pending_sapper_explosions() -> void:
	if processing_sapper_explosions or pending_sapper_explosions.is_empty():
		return
	processing_sapper_explosions = true
	var cursor := 0
	while cursor < pending_sapper_explosions.size():
		var point := pending_sapper_explosions[cursor]
		cursor += 1
		if defenses != null and is_instance_valid(defenses) and defenses.has_method("rock_impact"):
			defenses.call("rock_impact", to_global(point), SAPPER_EXPLOSION_RADIUS, SAPPER_EXPLOSION_DAMAGE, 0.0)
		elif human_army != null and is_instance_valid(human_army) and human_army.has_method("damage_area"):
			human_army.call("damage_area", human_army.to_local(to_global(point)), SAPPER_EXPLOSION_RADIUS, SAPPER_EXPLOSION_DAMAGE)
		damage_area(point, SAPPER_EXPLOSION_RADIUS, SAPPER_EXPLOSION_DAMAGE, true)
	pending_sapper_explosions.clear()
	processing_sapper_explosions = false
	if fx != null:
		fx.queue_redraw()

func damage_goblin(uid: int, damage: float, one_shot: bool = false, kingdom_credit: bool = false) -> bool:
	last_deaths = 0
	if not running or count == 0:
		return false
	var idx: int = int(uid_to_index.get(uid, -1))
	if idx < 0 or idx >= count:
		return false
	var lethal_hit := one_shot and (unit_traits[idx] & Units.TRAIT_ARMORED) == 0
	health[idx] = 0.0 if lethal_hit else maxf(0.0, health[idx] - maxf(0.0, damage))
	if health[idx] == 0:
		var death_pos := positions[idx]
		var killed_type := unit_types[idx]
		if (unit_traits[idx] & Units.TRAIT_EXPLODES_ON_DEATH) != 0:
			pending_sapper_explosions.append(death_pos)
		_remove_at(idx)
		last_deaths = 1
		fallen.emit(PackedVector2Array([death_pos]))
		if kingdom_credit:
			kingdom_units_killed.emit({killed_type: 1})
	return true

func damage_area(center: Vector2, radius: float, damage: float, from_sapper_blast: bool = false, kingdom_credit: bool = false) -> int:
	last_deaths = 0
	if not running or count == 0:
		return 0
	var r2 := radius * radius
	var picked := PackedInt32Array()
	if count > 128 and radius <= HASH_MAX_RADIUS:
		var x0 := clampi(floori((center.x - radius) / HASH_SIZE), 0, hash_cols - 1)
		var x1 := clampi(floori((center.x + radius) / HASH_SIZE), 0, hash_cols - 1)
		var y0 := clampi(floori((center.y - radius) / HASH_SIZE), 0, hash_rows - 1)
		var y1 := clampi(floori((center.y + radius) / HASH_SIZE), 0, hash_rows - 1)
		for hy in range(y0, y1 + 1):
			for hx in range(x0, x1 + 1):
				var i := hash_heads[hy * hash_cols + hx]
				while i >= 0:
					if positions[i].distance_squared_to(center) <= r2:
						picked.append(i)
					i = hash_next[i]
	else:
		for i in range(count):
			if positions[i].distance_squared_to(center) <= r2:
				picked.append(i)
	if picked.is_empty():
		return 0
	var hits := picked.size()
	var deaths := PackedVector2Array()
	var kingdom_kills: Dictionary = {}
	picked.sort()
	for k in range(hits - 1, -1, -1):
		var idx := picked[k]
		# A demolition charge can wipe nearby Goblins, but Sapper satchels are
		# shielded from sympathetic blast pressure to prevent automatic chain-wipes.
		if from_sapper_blast and unit_types[idx] == Units.SAPPER:
			continue
		health[idx] = maxf(0.0, health[idx] - maxf(0.0, damage))
		if health[idx] == 0:
			var death_pos := positions[idx]
			var killed_type := unit_types[idx]
			deaths.append(death_pos)
			if kingdom_credit:
				kingdom_kills[killed_type] = int(kingdom_kills.get(killed_type, 0)) + 1
			if (unit_traits[idx] & Units.TRAIT_EXPLODES_ON_DEATH) != 0:
				pending_sapper_explosions.append(death_pos)
			_remove_at(idx)
	last_deaths = deaths.size()
	if not deaths.is_empty():
		fallen.emit(deaths)
	if not kingdom_kills.is_empty():
		kingdom_units_killed.emit(kingdom_kills)
	return hits

func damage_arc(center: Vector2, direction: Vector2, radius: float, half_angle: float, damage: float, max_targets: int = -1, one_shot: bool = false, kingdom_credit: bool = false) -> int:
	last_deaths = 0
	if not running or count == 0:
		return 0
	var r2 := radius * radius
	var cos_limit := cos(half_angle)
	var aim := direction.normalized()
	var picked: Array[int] = []
	var picked_d: Array[float] = []
	if count > 128 and radius <= HASH_MAX_RADIUS:
		var x0 := clampi(floori((center.x - radius) / HASH_SIZE), 0, hash_cols - 1)
		var x1 := clampi(floori((center.x + radius) / HASH_SIZE), 0, hash_cols - 1)
		var y0 := clampi(floori((center.y - radius) / HASH_SIZE), 0, hash_rows - 1)
		var y1 := clampi(floori((center.y + radius) / HASH_SIZE), 0, hash_rows - 1)
		for hy in range(y0, y1 + 1):
			for hx in range(x0, x1 + 1):
				var i := hash_heads[hy * hash_cols + hx]
				while i >= 0:
					var offset := positions[i] - center
					var d2 := offset.length_squared()
					if d2 <= r2 and (d2 <= 1.0 or aim.dot(offset) >= cos_limit * sqrt(d2)):
						_insert_arc_pick(picked, picked_d, i, d2, max_targets)
					i = hash_next[i]
	else:
		for i in range(count):
			var offset := positions[i] - center
			var d2 := offset.length_squared()
			if d2 <= r2 and (d2 <= 1.0 or aim.dot(offset) >= cos_limit * sqrt(d2)):
				_insert_arc_pick(picked, picked_d, i, d2, max_targets)
	if picked.is_empty():
		return 0
	var hits := picked.size()
	var deaths := PackedVector2Array()
	var kingdom_kills: Dictionary = {}
	picked.sort()
	for k in range(picked.size() - 1, -1, -1):
		var idx: int = picked[k]
		var lethal_hit := one_shot and (unit_traits[idx] & Units.TRAIT_ARMORED) == 0
		health[idx] = 0.0 if lethal_hit else maxf(0.0, health[idx] - maxf(0.0, damage))
		if health[idx] == 0:
			var death_pos := positions[idx]
			var killed_type := unit_types[idx]
			deaths.append(death_pos)
			if kingdom_credit:
				kingdom_kills[killed_type] = int(kingdom_kills.get(killed_type, 0)) + 1
			if (unit_traits[idx] & Units.TRAIT_EXPLODES_ON_DEATH) != 0:
				pending_sapper_explosions.append(death_pos)
			_remove_at(idx)
	if not deaths.is_empty():
		fallen.emit(deaths)
	if not kingdom_kills.is_empty():
		kingdom_units_killed.emit(kingdom_kills)
	last_deaths = deaths.size()
	return hits

func _insert_arc_pick(picked: Array[int], picked_d: Array[float], i: int, d2: float, max_targets: int) -> void:
	if max_targets < 0:
		picked.append(i)
		return
	var score := d2 / _effective_aggro_weight(i)
	var at := picked.size()
	while at > 0 and picked_d[at - 1] > score:
		at -= 1
	picked.insert(at, i)
	picked_d.insert(at, score)
	if picked.size() > max_targets:
		picked.pop_back()
		picked_d.pop_back()

func _effective_aggro_weight(index: int) -> float:
	var weight := aggro_weights[index]
	return weight if weight > 0.0 else 1.0

func nearest_uid_in_radius(center: Vector2, radius: float) -> int:
	var radius_sq := radius * radius
	var best_score := INF
	var best_distance := INF
	var result := -1
	if count > 128 and radius <= HASH_MAX_RADIUS:
		var x0 := clampi(floori((center.x - radius) / HASH_SIZE), 0, hash_cols - 1)
		var x1 := clampi(floori((center.x + radius) / HASH_SIZE), 0, hash_cols - 1)
		var y0 := clampi(floori((center.y - radius) / HASH_SIZE), 0, hash_rows - 1)
		var y1 := clampi(floori((center.y + radius) / HASH_SIZE), 0, hash_rows - 1)
		for hy in range(y0, y1 + 1):
			for hx in range(x0, x1 + 1):
				var i := hash_heads[hy * hash_cols + hx]
				while i >= 0:
					var distance_sq := center.distance_squared_to(positions[i])
					if distance_sq <= radius_sq:
						var score := distance_sq / _effective_aggro_weight(i)
						if score < best_score or (is_equal_approx(score, best_score) and distance_sq < best_distance):
							best_score = score
							best_distance = distance_sq
							result = uids[i]
					i = hash_next[i]
		return result
	for i in range(count):
		var distance_sq := center.distance_squared_to(positions[i])
		if distance_sq <= radius_sq:
			var score := distance_sq / _effective_aggro_weight(i)
			if score < best_score or (is_equal_approx(score, best_score) and distance_sq < best_distance):
				best_score = score
				best_distance = distance_sq
				result = uids[i]
	return result

## Selects the nearby Goblin that is the most urgent threat to the Gate.
## Local distance still matters, but Goblins farther along the Spawn-to-Gate
## route receive a priority bonus so defenders intercept the units closest to
## breaking through instead of chasing harmless stragglers behind the line.
func best_gate_threat_uid(center: Vector2, radius: float, spawn_point: Vector2, gate_point: Vector2) -> int:
	if not running or count == 0 or radius <= 0.0:
		return -1
	var radius_sq := radius * radius
	var route := gate_point - spawn_point
	var route_length_sq := maxf(route.length_squared(), 1.0)
	var best_score := INF
	var best_distance_sq := INF
	var result := -1
	var x0 := clampi(floori((center.x - radius) / HASH_SIZE), 0, hash_cols - 1)
	var x1 := clampi(floori((center.x + radius) / HASH_SIZE), 0, hash_cols - 1)
	var y0 := clampi(floori((center.y - radius) / HASH_SIZE), 0, hash_rows - 1)
	var y1 := clampi(floori((center.y + radius) / HASH_SIZE), 0, hash_rows - 1)
	for hy in range(y0, y1 + 1):
		for hx in range(x0, x1 + 1):
			var index := hash_heads[hy * hash_cols + hx]
			while index >= 0:
				var distance_sq := center.distance_squared_to(positions[index])
				if distance_sq <= radius_sq:
					var progress := clampf((positions[index] - spawn_point).dot(route) / route_length_sq, 0.0, 1.0)
					var gate_urgency := 1.0 + progress * 3.0
					var damage_weight := clampf(maxf(0.5, gate_damages[index]), 0.5, 3.0)
					var score := distance_sq / (gate_urgency * damage_weight)
					if score < best_score or (is_equal_approx(score, best_score) and distance_sq < best_distance_sq):
						best_score = score
						best_distance_sq = distance_sq
						result = uids[index]
				index = hash_next[index]
	return result

func best_arc_direction(center: Vector2, radius: float, half_angle: float, preferred: Vector2 = Vector2.ZERO, samples: int = 32) -> Vector2:
	if not running or count == 0:
		return Vector2.INF
	var radius_sq := radius * radius
	var offsets := PackedVector2Array()
	var weights := PackedFloat32Array()
	if count > 128 and radius <= HASH_MAX_RADIUS:
		var x0 := clampi(floori((center.x - radius) / HASH_SIZE), 0, hash_cols - 1)
		var x1 := clampi(floori((center.x + radius) / HASH_SIZE), 0, hash_cols - 1)
		var y0 := clampi(floori((center.y - radius) / HASH_SIZE), 0, hash_rows - 1)
		var y1 := clampi(floori((center.y + radius) / HASH_SIZE), 0, hash_rows - 1)
		for hy in range(y0, y1 + 1):
			for hx in range(x0, x1 + 1):
				var i := hash_heads[hy * hash_cols + hx]
				while i >= 0:
					var offset := positions[i] - center
					if offset.length_squared() <= radius_sq:
						offsets.append(offset)
						weights.append(_effective_aggro_weight(i))
					i = hash_next[i]
	else:
		for i in range(count):
			var offset := positions[i] - center
			if offset.length_squared() <= radius_sq:
				offsets.append(offset)
				weights.append(_effective_aggro_weight(i))
	if offsets.is_empty():
		return Vector2.INF
	var cos_limit := cos(half_angle)
	var has_preferred := preferred.length_squared() > 0.01
	var base := preferred.angle() if has_preferred else 0.0
	var best_dir := Vector2.RIGHT.rotated(base)
	var best_weight := -INF
	var best_align := -INF
	var best_total := INF
	for k in range(samples):
		var dir := Vector2.RIGHT.rotated(base + TAU * float(k) / float(samples))
		var weight_total := 0.0
		var total_distance := 0.0
		for j in range(offsets.size()):
			var offset := offsets[j]
			var distance_sq := offset.length_squared()
			if distance_sq <= 1.0 or dir.dot(offset) >= cos_limit * sqrt(distance_sq):
				weight_total += weights[j]
				total_distance += distance_sq
		var align := dir.dot(preferred) if has_preferred else 0.0
		var better := weight_total > best_weight + 0.0001
		if not better and absf(weight_total - best_weight) <= 0.0001:
			if align > best_align + 0.0001:
				better = true
			elif absf(align - best_align) <= 0.0001 and total_distance < best_total:
				better = true
		if better:
			best_weight = weight_total
			best_align = align
			best_total = total_distance
			best_dir = dir
	return best_dir

func goblin_position(uid: int) -> Vector2:
	var idx: int = int(uid_to_index.get(uid, -1))
	return positions[idx] if (idx >= 0 and idx < count) else Vector2.INF

func nearest_in_radius(center: Vector2, radius: float) -> Vector2:
	var best := radius * radius
	var result := Vector2.INF
	if count > 128 and radius <= HASH_MAX_RADIUS:
		var x0 := clampi(floori((center.x - radius) / HASH_SIZE), 0, hash_cols - 1)
		var x1 := clampi(floori((center.x + radius) / HASH_SIZE), 0, hash_cols - 1)
		var y0 := clampi(floori((center.y - radius) / HASH_SIZE), 0, hash_rows - 1)
		var y1 := clampi(floori((center.y + radius) / HASH_SIZE), 0, hash_rows - 1)
		for hy in range(y0, y1 + 1):
			for hx in range(x0, x1 + 1):
				var i := hash_heads[hy * hash_cols + hx]
				while i >= 0:
					var d := center.distance_squared_to(positions[i])
					if d <= best:
						best = d
						result = positions[i]
					i = hash_next[i]
		return result
	for i in range(count):
		var d := center.distance_squared_to(positions[i])
		if d <= best:
			best = d
			result = positions[i]
	return result

func most_attractive_in_radius(center: Vector2, radius: float) -> Vector2:
	# Position-returning counterpart to nearest_uid_in_radius, used by defenders
	# that steer toward a target rather than keeping a stable UID.
	var radius_sq := radius * radius
	var best_score := INF
	var best_distance := INF
	var result := Vector2.INF
	if count > 128 and radius <= HASH_MAX_RADIUS:
		var x0 := clampi(floori((center.x - radius) / HASH_SIZE), 0, hash_cols - 1)
		var x1 := clampi(floori((center.x + radius) / HASH_SIZE), 0, hash_cols - 1)
		var y0 := clampi(floori((center.y - radius) / HASH_SIZE), 0, hash_rows - 1)
		var y1 := clampi(floori((center.y + radius) / HASH_SIZE), 0, hash_rows - 1)
		for hy in range(y0, y1 + 1):
			for hx in range(x0, x1 + 1):
				var i := hash_heads[hy * hash_cols + hx]
				while i >= 0:
					var distance_sq := center.distance_squared_to(positions[i])
					if distance_sq <= radius_sq:
						var score := distance_sq / _effective_aggro_weight(i)
						if score < best_score or (is_equal_approx(score, best_score) and distance_sq < best_distance):
							best_score = score
							best_distance = distance_sq
							result = positions[i]
					i = hash_next[i]
		return result
	for i in range(count):
		var distance_sq := center.distance_squared_to(positions[i])
		if distance_sq <= radius_sq:
			var score := distance_sq / _effective_aggro_weight(i)
			if score < best_score or (is_equal_approx(score, best_score) and distance_sq < best_distance):
				best_score = score
				best_distance = distance_sq
				result = positions[i]
	return result

func count_in_radius(center: Vector2, radius: float) -> int:
	var total := 0
	var r2 := radius * radius
	if count > 128 and radius <= HASH_MAX_RADIUS:
		var x0 := clampi(floori((center.x - radius) / HASH_SIZE), 0, hash_cols - 1)
		var x1 := clampi(floori((center.x + radius) / HASH_SIZE), 0, hash_cols - 1)
		var y0 := clampi(floori((center.y - radius) / HASH_SIZE), 0, hash_rows - 1)
		var y1 := clampi(floori((center.y + radius) / HASH_SIZE), 0, hash_rows - 1)
		for hy in range(y0, y1 + 1):
			for hx in range(x0, x1 + 1):
				var i := hash_heads[hy * hash_cols + hx]
				while i >= 0:
					if center.distance_squared_to(positions[i]) <= r2:
						total += 1
					i = hash_next[i]
		return total
	for i in range(count):
		if center.distance_squared_to(positions[i]) <= r2:
			total += 1
	return total

## Select the densest local group, then lead it using its current average
## simulation velocity. The same API exists on SwarmGPU so gameplay decisions
## do not differ by renderer.
func predict_dense_cluster(lead_seconds: float, search_radius: float = 104.0, sample_budget: int = 32) -> Dictionary:
	if not running or count <= 0:
		return {}
	var safe_radius := maxf(24.0, search_radius)
	var stride := maxi(1, ceili(float(count) / float(maxi(1, sample_budget))))
	var best_center := Vector2.INF
	var best_density := 0
	for i in range(0, count, stride):
		var candidate := positions[i]
		var density := count_in_radius(candidate, safe_radius)
		if density > best_density:
			best_density = density
			best_center = candidate
	if best_center == Vector2.INF or best_density <= 0:
		return {}
	var radius_sq := safe_radius * safe_radius
	var position_sum := Vector2.ZERO
	var velocity_sum := Vector2.ZERO
	var members := 0
	for i in range(count):
		if positions[i].distance_squared_to(best_center) > radius_sq:
			continue
		position_sum += positions[i]
		velocity_sum += velocities[i]
		members += 1
	if members <= 0:
		return {}
	var current_center := position_sum / float(members)
	var average_velocity := (velocity_sum / float(members)).limit_length(132.0)
	var lead := clampf(lead_seconds, 0.0, 3.0)
	var predicted := current_center + average_velocity * lead
	predicted.x = clampf(predicted.x, 0.0, navigation.map_size.x - 1.0)
	predicted.y = clampf(predicted.y, 0.0, navigation.map_size.y - 1.0)
	return {
		"position": predicted,
		"current_position": current_center,
		"velocity": average_velocity,
		"count": members,
	}

## Area damage from Kingdom spells awards Royal Favor for resulting kills.
func apply_kingdom_area_damage(center: Vector2, radius: float, damage: float) -> int:
	return damage_area(center, radius, damage, false, true)

func combat_damage_in_radius(center: Vector2, radius: float, max_attackers: int, human_only: bool = false, warden_only: bool = false) -> float:
	if max_attackers <= 0:
		return 0.0
	var total := 0.0
	var hits := 0
	var r2 := radius * radius
	var frenzy := _frenzy_scale()
	if count > 128 and radius <= HASH_MAX_RADIUS:
		var x0 := clampi(floori((center.x - radius) / HASH_SIZE), 0, hash_cols - 1)
		var x1 := clampi(floori((center.x + radius) / HASH_SIZE), 0, hash_cols - 1)
		var y0 := clampi(floori((center.y - radius) / HASH_SIZE), 0, hash_rows - 1)
		var y1 := clampi(floori((center.y + radius) / HASH_SIZE), 0, hash_rows - 1)
		for hy in range(y0, y1 + 1):
			for hx in range(x0, x1 + 1):
				var i := hash_heads[hy * hash_cols + hx]
				while i >= 0:
					if (not human_only or (unit_traits[i] & Units.TRAIT_ENGAGES_HUMANS) != 0) and (not warden_only or (unit_traits[i] & Units.TRAIT_ENGAGES_WARDENS) != 0) and combat_damages[i] > 0.0 and center.distance_squared_to(positions[i]) <= r2:
						total += combat_damages[i] * frenzy
						hits += 1
						if hits >= max_attackers:
							return total
					i = hash_next[i]
		return total
	for i in range(count):
		if (human_only and (unit_traits[i] & Units.TRAIT_ENGAGES_HUMANS) == 0) or (warden_only and (unit_traits[i] & Units.TRAIT_ENGAGES_WARDENS) == 0) or combat_damages[i] <= 0.0 or center.distance_squared_to(positions[i]) > r2:
			continue
		total += combat_damages[i] * frenzy
		hits += 1
		if hits >= max_attackers:
			break
	return total

func _frenzy_scale() -> float:
	return frenzy_multiplier if frenzy_time > 0.0 else 1.0

func _goblin_tint(visual_id: int = Units.VISUAL_GOBLIN) -> Color:
	if visual_id == Units.VISUAL_TANK_ORC:
		var tank_tint := Color(visual_rng.randf_range(0.92, 1.0), visual_rng.randf_range(0.64, 0.76), visual_rng.randf_range(0.46, 0.58))
		return tank_tint.darkened(0.08) if visual_rng.randf() < 0.12 else tank_tint
	if visual_id == Units.VISUAL_SAPPER:
		return Color(0.94, visual_rng.randf_range(0.55, 0.68), 0.43)
	if visual_id == Units.VISUAL_GOBLIN_ARCHER:
		return Color(0.72, 0.88, 0.64)
	var base := Color(visual_rng.randf_range(0.74, 1.0), visual_rng.randf_range(0.84, 1.0), visual_rng.randf_range(0.66, 0.98))
	return base.darkened(0.16) if visual_rng.randf() < 0.12 else base

func _hash_insert(a: int, p: Vector2) -> void:
	var x := clampi(floori(p.x / HASH_SIZE), 0, hash_cols - 1)
	var y := clampi(floori(p.y / HASH_SIZE), 0, hash_rows - 1)
	var h := y * hash_cols + x
	cell_of[a] = h
	hash_next[a] = hash_heads[h]
	hash_heads[h] = a

func _hash_unlink(i: int) -> void:
	var h := cell_of[i]
	var cur := hash_heads[h]
	if cur == i:
		hash_heads[h] = hash_next[i]
		return
	while cur >= 0:
		var nx := hash_next[cur]
		if nx == i:
			hash_next[cur] = hash_next[i]
			return
		cur = nx

func _rebuild_hash() -> void:
	hash_heads.fill(-1)
	var cols := hash_cols
	var max_x := cols - 1
	var max_y := hash_rows - 1
	var inv := 1.0 / HASH_SIZE
	for a in range(count):
		var p := positions[a]
		var h := clampi(int(p.y * inv), 0, max_y) * cols + clampi(int(p.x * inv), 0, max_x)
		cell_of[a] = h
		hash_next[a] = hash_heads[h]
		hash_heads[h] = a

func _spawn_clear(p: Vector2, unit_radius: float = -1.0) -> bool:
	var radius := ball_radius if unit_radius < 0.0 else maxf(1.0, unit_radius)
	var cx := clampi(floori(p.x / HASH_SIZE), 0, hash_cols - 1)
	var cy := clampi(floori(p.y / HASH_SIZE), 0, hash_rows - 1)
	var search_span := maxi(1, ceili((radius + max_unit_radius) / HASH_SIZE))
	for y in range(maxi(0, cy - search_span), mini(hash_rows, cy + search_span + 1)):
		for x in range(maxi(0, cx - search_span), mini(hash_cols, cx + search_span + 1)):
			var b := hash_heads[y * hash_cols + x]
			while b >= 0:
				var min_distance := radius + collision_radii[b]
				if p.distance_squared_to(positions[b]) < min_distance * min_distance:
					return false
				b = hash_next[b]
	return true

func _solve_crowd() -> void:
	var total := count
	if total <= 1:
		_rebuild_hash()
		return
	var passes := 1 if total >= 900 else (2 if total >= 160 else 3)
	var base_limit := 6 if total >= 2000 else (8 if total >= 900 else (14 if total >= 300 else CELL_LIMIT))
	var cell_limit := maxi(3, int(float(base_limit) * limit_scale))
	var step := 2 if (total >= 1500 and limit_scale < 0.7) else 1
	var cols := hash_cols
	var rows := hash_rows
	var geom: Geometry = navigation.geometry
	var mask: PackedByteArray = geom.safe_mask
	var mw: int = geom.mask_size.x
	var mh: int = geom.mask_size.y
	var forward := CROWD_FORWARD_OFFSETS
	var pos := positions
	var radii := collision_radii
	var heads := hash_heads
	var nexts := hash_next
	var cells := cell_of
	for pass_index in range(passes):
		_rebuild_hash()
		var phase := (tick & 1) if step == 2 else 0
		for a in range(phase, total, step):
			var cell := cells[a]
			var cx := cell % cols
			var cy := int(cell / cols)
			var pa := pos[a]
			var ra := radii[a]
			# Same-cell pairs: each unordered pair resolves once (b > a).
			var b := heads[cell]
			var seen := 0
			while b >= 0 and seen < cell_limit:
				if b > a:
					var pb := pos[b]
					var dx := pa.x - pb.x
					var dy := pa.y - pb.y
					var d2 := dx * dx + dy * dy
					var min_distance := ra + radii[b]
					if d2 < min_distance * min_distance:
						var cx_push := 3.0 if ((a + b) & 1) == 0 else -3.0
						var cy_push := 3.0 if ((a ^ b) & 2) == 0 else -3.0
						if d2 > 0.0001:
							var dist := sqrt(d2)
							var inv := (min_distance - dist + 0.02) * 0.5 * CROWD_STIFFNESS / dist
							cx_push = dx * inv
							cy_push = dy * inv
						var ax := int((pa.x + cx_push) * 0.5)
						var ay := int((pa.y + cy_push) * 0.5)
						var bx := int((pb.x - cx_push) * 0.5)
						var by := int((pb.y - cy_push) * 0.5)
						if ax >= 0 and ay >= 0 and ax < mw and ay < mh and mask[ay * mw + ax] != 0:
							pa.x += cx_push
							pa.y += cy_push
						if bx >= 0 and by >= 0 and bx < mw and by < mh and mask[by * mw + bx] != 0:
							pos[b] = Vector2(pb.x - cx_push, pb.y - cy_push)
				b = nexts[b]
				seen += 1
			# Forward neighbour cells cover the other eight neighbours once.
			for offset: Vector2i in forward:
				var nx: int = cx + offset.x
				var ny: int = cy + offset.y
				if nx < 0 or nx >= cols or ny < 0 or ny >= rows:
					continue
				b = heads[ny * cols + nx]
				seen = 0
				while b >= 0 and seen < cell_limit:
					var pb := pos[b]
					var dx := pa.x - pb.x
					var dy := pa.y - pb.y
					var d2 := dx * dx + dy * dy
					var min_distance := ra + radii[b]
					if d2 < min_distance * min_distance:
						var cx_push := 3.0 if ((a + b) & 1) == 0 else -3.0
						var cy_push := 3.0 if ((a ^ b) & 2) == 0 else -3.0
						if d2 > 0.0001:
							var dist := sqrt(d2)
							var inv := (min_distance - dist + 0.02) * 0.5 * CROWD_STIFFNESS / dist
							cx_push = dx * inv
							cy_push = dy * inv
						var ax := int((pa.x + cx_push) * 0.5)
						var ay := int((pa.y + cy_push) * 0.5)
						var bx := int((pb.x - cx_push) * 0.5)
						var by := int((pb.y - cy_push) * 0.5)
						if ax >= 0 and ay >= 0 and ax < mw and ay < mh and mask[ay * mw + ax] != 0:
							pa.x += cx_push
							pa.y += cy_push
						if bx >= 0 and by >= 0 and bx < mw and by < mh and mask[by * mw + bx] != 0:
							pos[b] = Vector2(pb.x - cx_push, pb.y - cy_push)
					b = nexts[b]
					seen += 1
			pos[a] = pa
	# Separation can move units across cell boundaries during the final pass.
	# Rebuild once here so queries from Defenses on the next tick use current positions.
	_rebuild_hash()

func _upload_swarm(alpha: float) -> void:
	var start := Time.get_ticks_usec()
	var wob := waddle
	var clock := gait_clock
	var tank_count := 0
	var archer_count := 0
	for a in range(count):
		var pa := previous[a]
		var pos := positions[a]
		var scale := size_jitter[a]
		if health[a] < max_health[a]:
			scale *= 0.9
		var pf := previous_facings[a]
		var cf := facings[a]
		var fxx := pf.x + (cf.x - pf.x) * alpha
		var fyy := pf.y + (cf.y - pf.y) * alpha
		if wob > 0.0:
			var th := sin(clock * (0.8 + wander_speed[a] * 0.25) + wander_phase[a]) * wob
			var rx := fxx - fyy * th
			fyy = fyy + fxx * th
			fxx = rx
		var fx_v := -fxx * scale
		var fy_v := -fyy * scale
		var x := pa.x + (pos.x - pa.x) * alpha
		var y := pa.y + (pos.y - pa.y) * alpha
		var base := a * 12
		instance_buffer[base] = fy_v
		instance_buffer[base + 1] = fx_v
		instance_buffer[base + 3] = x
		instance_buffer[base + 4] = -fx_v
		instance_buffer[base + 5] = fy_v
		instance_buffer[base + 7] = y
		if visual_ids[a] == Units.VISUAL_TANK_ORC and tank_multimesh != null:
			var tank_base := tank_count * 12
			tank_instance_buffer[tank_base] = fy_v
			tank_instance_buffer[tank_base + 1] = fx_v
			tank_instance_buffer[tank_base + 3] = x
			tank_instance_buffer[tank_base + 4] = -fx_v
			tank_instance_buffer[tank_base + 5] = fy_v
			tank_instance_buffer[tank_base + 7] = y
			tank_instance_buffer[tank_base + 8] = 1.0
			tank_instance_buffer[tank_base + 9] = 1.0
			tank_instance_buffer[tank_base + 10] = 1.0
			tank_instance_buffer[tank_base + 11] = 1.0
			tank_count += 1
		elif visual_ids[a] == Units.VISUAL_GOBLIN_ARCHER and archer_multimesh != null:
			var archer_base := archer_count * 12
			archer_instance_buffer[archer_base] = fy_v
			archer_instance_buffer[archer_base + 1] = fx_v
			archer_instance_buffer[archer_base + 3] = x
			archer_instance_buffer[archer_base + 4] = -fx_v
			archer_instance_buffer[archer_base + 5] = fy_v
			archer_instance_buffer[archer_base + 7] = y
			archer_instance_buffer[archer_base + 8] = 1.0
			archer_instance_buffer[archer_base + 9] = 1.0
			archer_instance_buffer[archer_base + 10] = 1.0
			archer_instance_buffer[archer_base + 11] = 1.0
			archer_count += 1
	multimesh.buffer = instance_buffer
	multimesh.visible_instance_count = count
	if tank_multimesh != null:
		tank_multimesh.visible_instance_count = tank_count
		if tank_count > 0:
			tank_multimesh.buffer = tank_instance_buffer
	if archer_multimesh != null:
		archer_multimesh.visible_instance_count = archer_count
		if archer_count > 0:
			archer_multimesh.buffer = archer_instance_buffer
	upload_ms = lerpf(upload_ms, float(Time.get_ticks_usec() - start) / 1000.0, 0.15)

func _process(delta: float) -> void:
	if running and count > 0:
		gait_clock += delta * 9.0
		_upload_swarm(Engine.get_physics_interpolation_fraction())
	if fx != null and (banner_time > 0.0 or warboss_active or sapper_count > 0):
		fx.queue_redraw()

func _draw_overlay(canvas: CanvasItem) -> void:
	if sapper_count > 0:
		_draw_sapper_overlays(canvas)
	if banner_time > 0.0:
		_draw_banner_world(canvas)
	if warboss_active:
		_draw_warboss_world(canvas)

func _draw_sapper_overlays(canvas: CanvasItem) -> void:
	var t := Time.get_ticks_msec() * 0.001
	for i in range(count):
		if unit_types[i] != Units.SAPPER:
			continue
		var p := positions[i]
		var back := p - facings[i].normalized() * 4.0 + Vector2(2.0, 2.0)
		# A compact satchel marker distinguishes the demolition specialist in crowds.
		canvas.draw_rect(Rect2(back + Vector2(-4.0, -3.0), Vector2(8.0, 7.0)), Color("493326"))
		canvas.draw_rect(Rect2(back + Vector2(-3.0, -2.0), Vector2(6.0, 5.0)), Color("b66a35"))
		canvas.draw_line(back + Vector2(2.0, -2.0), back + Vector2(4.0, -6.0), Color("e6c56c"), 1.5, true)
		if sapper_fusing[i] != 0:
			var progress := clampf(1.0 - sapper_fuse_timers[i] / SAPPER_FUSE_DURATION, 0.0, 1.0)
			var pulse := 0.85 + 0.15 * sin(t * 15.0)
			canvas.draw_circle(p, SAPPER_EXPLOSION_RADIUS * 0.18, Color(1.0, 0.28, 0.08, 0.10 * pulse))
			canvas.draw_arc(p, SAPPER_EXPLOSION_RADIUS, 0.0, TAU, 48, Color(1.0, 0.32, 0.10, 0.30 + 0.24 * pulse), 1.8, true)
			canvas.draw_arc(p, SAPPER_EXPLOSION_RADIUS + 4.0, -PI * 0.5, -PI * 0.5 + TAU * progress, 40, Color("ffd06a"), 2.6, true)

func _draw_banner_world(canvas: CanvasItem) -> void:
	var p := banner_pos
	var r := banner_radius
	var t := Time.get_ticks_msec() * 0.001
	var fade := clampf(banner_time / 0.8, 0.0, 1.0)
	var gold := Color("e6ad57")
	canvas.draw_arc(p, r, 0, TAU, 64, Color(gold, (0.34 + 0.22 * (0.5 + 0.5 * sin(t * 6.0))) * fade), 2.0, true)
	var dash_col := Color(gold, 0.5 * fade)
	for k in range(24):
		var a0 := TAU * float(k) / 24.0 + t * 0.5
		canvas.draw_arc(p, r * 0.62, a0, a0 + TAU / 48.0, 3, dash_col, 1.5, false)
	var top := p + Vector2(0, -46)
	canvas.draw_line(p + Vector2(0, 6), top, Color("2a1c12"), 5.0, true)
	canvas.draw_line(p + Vector2(0, 6), top, gold, 2.5, true)
	var wave := sin(t * 8.0) * 3.0
	canvas.draw_colored_polygon(PackedVector2Array([top, top + Vector2(24, 7 + wave), top + Vector2(14, 13), top + Vector2(24, 20 + wave), top + Vector2(0, 22)]), Color(gold, 0.92 * fade))
	canvas.draw_circle(p + Vector2(0, 6), 4.5, Color(gold, fade))
	var bar := Rect2(p + Vector2(-20, -58), Vector2(40, 4))
	canvas.draw_rect(bar, Color(0.03, 0.05, 0.04, 0.7))
	canvas.draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(banner_time / maxf(0.1, banner_duration), 0.0, 1.0), bar.size.y)), Color(gold, 0.9))

func _draw_warboss_world(canvas: CanvasItem) -> void:
	var alpha := Engine.get_physics_interpolation_fraction() if running else 1.0
	var p := prev_warboss_pos.lerp(warboss_pos, alpha)
	var r := warboss_radius
	var t := Time.get_ticks_msec() * 0.001
	var orange := Color("e8793f")
	canvas.draw_arc(p, r, 0, TAU, 64, Color(orange, 0.22 + 0.06 * sin(t * 3.0)), 2.0, true)
	for k in range(18):
		var a0 := TAU * float(k) / 18.0 + t * 0.4
		canvas.draw_arc(p, r * 0.82, a0, a0 + TAU / 36.0, 3, Color(orange, 0.34), 1.5, false)
	canvas.draw_circle(p, 34.0, Color(Color("c45b3b"), 0.12 + 0.04 * sin(t * 4.0)))
	canvas.draw_circle(p + Vector2(3, 6), 20.0, Color(0.05, 0.07, 0.05, 0.45))
	canvas.draw_circle(p, 18.0, Color("3a2a20"))
	canvas.draw_circle(p, 15.5, Color("6b8f4a"))
	canvas.draw_circle(p + Vector2(-13, -4), 7.5, Color("7f5a3a"))
	canvas.draw_circle(p + Vector2(13, -4), 7.5, Color("7f5a3a"))
	canvas.draw_circle(p + Vector2(0, -6), 9.5, Color("8ebc5a"))
	canvas.draw_colored_polygon(PackedVector2Array([p + Vector2(-7, -13), p + Vector2(-18, -25), p + Vector2(-10, -7)]), Color("d8c58e"))
	canvas.draw_colored_polygon(PackedVector2Array([p + Vector2(7, -13), p + Vector2(18, -25), p + Vector2(10, -7)]), Color("d8c58e"))
	canvas.draw_line(p + Vector2(-5, 2), p + Vector2(-1, 7), Color("f0e8d3"), 2.0, true)
	canvas.draw_line(p + Vector2(5, 2), p + Vector2(1, 7), Color("f0e8d3"), 2.0, true)
	canvas.draw_circle(p + Vector2(-4.5, -7), 2.2, Color("ffd166"))
	canvas.draw_circle(p + Vector2(4.5, -7), 2.2, Color("ffd166"))
	canvas.draw_circle(p + Vector2(-4.5, -7), 1.0, Color("1a120c"))
	canvas.draw_circle(p + Vector2(4.5, -7), 1.0, Color("1a120c"))
	var base_aim: Vector2 = warboss_swing_dir if warboss_swing > 0.0 else warboss_facing
	var axe_angle := base_aim.angle() + (-1.0 + (1.0 - clampf(warboss_swing / 0.28, 0.0, 1.0)) * 2.1 if warboss_swing > 0.0 else -0.55)
	var axe_dir := Vector2.RIGHT.rotated(axe_angle)
	var axe_perp := axe_dir.orthogonal()
	var axe_top := p + axe_dir * 34.0
	canvas.draw_line(p + axe_dir * 12.0, axe_top, Color("6b4a2c"), 3.5, true)
	canvas.draw_colored_polygon(PackedVector2Array([axe_top - axe_dir * 4.0, axe_top + axe_dir * 8.0 + axe_perp * 11.0, axe_top - axe_dir * 4.0 + axe_perp * 12.0, axe_top - axe_dir * 8.0 + axe_perp * 2.0]), Color("d7dde4"))
	var hp_ratio := clampf(warboss_hp / maxf(1.0, warboss_max_hp), 0.0, 1.0)
	var bar_pos := p + Vector2(-30, -50)
	var bar_size := Vector2(60, 6)
	canvas.draw_rect(Rect2(bar_pos - Vector2(3, 3), bar_size + Vector2(6, 12)), Color(0.04, 0.06, 0.05, 0.82))
	canvas.draw_rect(Rect2(bar_pos, bar_size), Color("1c2a22"))
	canvas.draw_rect(Rect2(bar_pos, Vector2(bar_size.x * hp_ratio, bar_size.y)), Color("e8793f") if hp_ratio > 0.35 else Color("e05d4f"))
	canvas.draw_rect(Rect2(bar_pos, bar_size), Color("f0d9a8"), false, 1.0)
	canvas.draw_rect(Rect2(bar_pos + Vector2(0, bar_size.y + 3.0), Vector2(bar_size.x * clampf(warboss_time / maxf(0.1, warboss_duration), 0.0, 1.0), 2.0)), Color("8ebc72"))
