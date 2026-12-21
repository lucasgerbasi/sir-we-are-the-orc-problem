extends MultiMeshInstance2D
## GPU movement + crowding. Needs the Forward+ or Mobile renderer.
## Put it beside NavigationField. The CPU fallback is implemented in SwarmCPU.gd.

const TEX_W := 256
const CELL := 11.0        # one goblin diameter (radius 5.5)
const FIELD_CELL := 4.0   # resolution of the flow/wall texture
const MAX_EVENTS := 128
const MAX_GOBLINS := 30000
const Units = preload("res://Units.gd")
const READ_EVERY := 8      # physics ticks between position readbacks
const BUCKET := 32.0
const Geometry = preload("res://TerrainGeometry.gd")
const Nav = preload("res://NavigationField.gd")
const FXScript = preload("res://DefenseFX.gd")
const WARBOSS_RADIUS := 150.0
const WARBOSS_RING := 50.0
const WARBOSS_SPEED := 52.0
const WARBOSS_MAX_HP := 44.0
const WARBOSS_SMASH_INTERVAL := 0.9
const WARBOSS_HIT_RADIUS := 6.0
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
const ENGAGE_INTERVAL := 0.32
const ENGAGE_SPEED_SCALE := 0.3
const HUMAN_ENGAGE_SPEED_SCALE := 0.0
const ENGAGE_FLAG_STRUCTURE := 1
const ENGAGE_FLAG_HUMAN := 2
const ENGAGE_MAX_ATTACKERS_PER_DEFENDER := 3
const WARBOSS_SPRITE_HEIGHT := 68.0

signal gate_hits(damage: float, units: int)
signal killed(amount: int)
signal exhausted
# declared so existing connections don't fail; not emitted yet
signal fallen(points: PackedVector2Array)
signal warboss_ended(fell: bool)
signal kingdom_units_killed(unit_counts: Dictionary)
signal victory_rush_ended(bonus_count: int)

@export var unit_health := 1.0
@export var speed := 88.0
@export var sprite_width := 22.0

@onready var navigation: Nav = $"../NavigationField"

var rd: RenderingDevice
var shader: RID
var pipeline: RID
var uniform_set: RID
var rids: Array[RID] = []
var field_tex: RID
var out_tex: Texture2DRD
var grid := Vector2i.ZERO
var map := Vector2.ZERO
var ready_to_run := false
var running := false
var event_buf: RID
var result_buf: RID
var stats_buf: RID
var state_buf: RID
var health_buf: RID
var pending: Array = []
var asked := {}
var answers := {}
var seen_kills := 0
var seen_gate := 0
var generation := 0
var tick := 0

var target := 0
var spawned := 0
var capacity := 0
var spawn_points: Array = []
var extra_spawns: Array[Vector2] = []

# Latest readback of living goblins (a few frames old)
var count := 0
var positions := PackedVector2Array()
var uids := PackedInt32Array()
var slot_pos := PackedVector2Array()
var slot_velocities := PackedVector2Array()
var slot_alive := PackedByteArray()
var last_state_readback_frame := 0
var buckets := {}

# Read by Main/HUD. These features still need porting.
var human_army
var sim_ms := 0.0
var sapper_count := 0
var banner_pos := Vector2.ZERO
var banner_time := 0.0
var banner_radius := 190.0
var banner_duration := 0.0
var warboss_active := false
var warboss_pos := Vector2.ZERO
var warboss_hp := 0.0
var warboss_max_hp := 44.0
var warboss_time := 0.0
var warboss_duration := 0.0
var warboss_radius := 150.0
var prev_warboss_pos := Vector2.ZERO
var warboss_facing := Vector2.RIGHT
var warboss_swing := 0.0
var warboss_swing_dir := Vector2.RIGHT
var warboss_smash_timer := 0.0
var warboss_texture: Texture2D = null
var fx: Node2D
@onready var defenses = get_node_or_null("../Defenses")
var queue: Array[int] = []
var slot_type := PackedInt32Array()
var specials := {}    # slot -> state of a sapper or archer
var writes: Array = [] # [which, byte offset, bytes]
var unit_buf: RID
var kind_image: Image
var kind_tex: ImageTexture
var self_deaths := 0
var seen_gate_damage := 0
var seen_types := PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0])
var human_timer := 0.0
var last_deaths := 0

# Cached base flow+walk field bytes. Rally angles are injected on demand
# without re-sampling the whole map.
var _base_field_cache := PackedByteArray()
var _base_field_size := Vector2i.ZERO

# Engagement pass state.
var _engage_timer := 0.0
var _engaged := PackedByteArray()
var _engage_prev := PackedByteArray()

# Victory rush state.
var victory_rush_active := false
var victory_rush_time := 0.0
var victory_rush_duration := 0.0
var victory_rush_bonus_count := 0

func _walkable(p: Vector2) -> bool:
	var g = navigation.geometry
	var x := clampi(int(p.x * 0.5), 0, g.mask_size.x - 1)
	var y := clampi(int(p.y * 0.5), 0, g.mask_size.y - 1)
	return g.safe_mask[y * g.mask_size.x + x] != 0

func _spawn_points() -> Array:
	var points := []
	for y in grid.y:
		for x in grid.x:
			var p := (Vector2(x, y) + Vector2(0.5, 0.5)) * CELL
			if _walkable(p) and navigation.flow_at(p).length_squared() > 0.1:
				points.append(p)
	var origin: Vector2 = navigation.spawn_position
	points.sort_custom(func(a, b): return a.distance_squared_to(origin) < b.distance_squared_to(origin))
	return points.slice(0, 120)

func _field_size() -> Vector2i:
	return Vector2i((map / FIELD_CELL).ceil())

func _compute_base_field() -> void:
	var size := _field_size()
	_base_field_size = size
	var data := PackedFloat32Array()
	data.resize(size.x * size.y * 4)
	for y in size.y:
		for x in size.x:
			var p := (Vector2(x, y) + Vector2(0.5, 0.5)) * FIELD_CELL
			var flow: Vector2 = navigation.flow_at(p).normalized()
			var i := (y * size.x + x) * 4
			data[i] = flow.x
			data[i + 1] = flow.y
			data[i + 2] = 1.0 if _walkable(p) else 0.0
			data[i + 3] = -10.0
	_base_field_cache = data.to_byte_array()

func _apply_rally_to_base() -> PackedByteArray:
	# Only recompute the rally-angle column for cells inside the banner radius.
	# The base flow+walk columns are reused unchanged. This replaces the old
	# full-map re-sampling that froze the game on every banner place/expire.
	var result := _base_field_cache.duplicate()
	var size := _base_field_size
	var banner_radius_sq := banner_radius * banner_radius
	var min_x := maxi(0, int((banner_pos.x - banner_radius) / FIELD_CELL) - 1)
	var max_x := mini(size.x - 1, int((banner_pos.x + banner_radius) / FIELD_CELL) + 1)
	var min_y := maxi(0, int((banner_pos.y - banner_radius) / FIELD_CELL) - 1)
	var max_y := mini(size.y - 1, int((banner_pos.y + banner_radius) / FIELD_CELL) + 1)
	for y in range(min_y, max_y + 1):
		for x in range(min_x, max_x + 1):
			var p := (Vector2(x, y) + Vector2(0.5, 0.5)) * FIELD_CELL
			if banner_pos.distance_squared_to(p) > banner_radius_sq:
				continue
			var rally: Vector2 = navigation.rally_flow_at(p)
			var byte_offset := (y * size.x + x) * 16 + 12
			result.encode_float(byte_offset, rally.angle() if rally.length_squared() > 0.01 else -10.0)
	return result

func _field_bytes() -> PackedByteArray:
	if _base_field_cache.is_empty() or _base_field_size != _field_size():
		_compute_base_field()
	if banner_time <= 0.0:
		return _base_field_cache
	return _apply_rally_to_base()

## Call after walls or blockers change.
func rebuild_field() -> void:
	if not ready_to_run:
		return
	_base_field_cache.clear()
	var bytes := _field_bytes()
	RenderingServer.call_on_render_thread(func(): rd.texture_update(field_tex, 0, bytes))

## Fast path for banner place/expire: reuses the cached base field and only
## recomputes the rally column inside banner_radius.
func _rebuild_field_for_banner() -> void:
	if not ready_to_run:
		return
	var bytes := _field_bytes()
	RenderingServer.call_on_render_thread(func(): rd.texture_update(field_tex, 0, bytes))

func relocate_after_blockage() -> void:
	rebuild_field()

func start_raid(amount := 100, speed_multiplier := 1.0, extra_health := 0, _bite := 0, composition := {}) -> void:
	clear_swarm()
	if RenderingServer.get_rendering_device() == null:
		push_error("SwarmGPU needs the Forward+ or Mobile renderer")
		return
	map = Vector2(navigation.map_size)
	grid = Vector2i((map / CELL).ceil())
	spawn_points = _spawn_points()
	if spawn_points.is_empty():
		push_error("No walkable spawn points")
		return
	target = clampi(amount, 1, MAX_GOBLINS)
	capacity = mini(MAX_GOBLINS, target + 2000)  # room for reinforcements
	speed = 88.0 * speed_multiplier
	queue = _build_queue(composition)
	slot_type.resize(capacity)
	var rows := ceili(capacity / float(TEX_W))
	kind_image = Image.create(TEX_W, rows, false, Image.FORMAT_R8)
	kind_tex = ImageTexture.create_from_image(kind_image)
	unit_health = 1.0 + extra_health
	slot_pos.resize(capacity)
	slot_velocities.resize(capacity)
	slot_velocities.fill(Vector2.ZERO)
	slot_alive.resize(capacity)
	slot_alive.fill(0)
	out_tex = Texture2DRD.new()
	_setup_drawing()
	running = true
	ready_to_run = true
	_base_field_cache.clear()
	RenderingServer.call_on_render_thread(_init_gpu.bind(_field_bytes(), out_tex, capacity))

func stop_raid() -> void:
	running = false
	victory_rush_active = false

func clear_swarm() -> void:
	generation += 1
	running = false
	victory_rush_active = false
	victory_rush_time = 0.0
	victory_rush_duration = 0.0
	victory_rush_bonus_count = 0
	_engage_timer = 0.0
	_engaged.resize(0)
	_engage_prev.resize(0)
	_base_field_cache.clear()
	_base_field_size = Vector2i.ZERO
	if ready_to_run:
		ready_to_run = false
		RenderingServer.call_on_render_thread(_free_gpu)
	multimesh = null
	target = 0
	spawned = 0
	count = 0
	seen_kills = 0
	seen_gate = 0
	positions.clear()
	uids.clear()
	buckets.clear()
	slot_velocities.resize(0)
	last_state_readback_frame = 0
	pending.clear()
	asked.clear()
	answers.clear()
	extra_spawns.clear()
	queue.clear()
	specials.clear()
	writes.clear()
	self_deaths = 0
	seen_gate_damage = 0
	seen_types.fill(0)
	sapper_count = 0
	banner_time = 0.0
	_clear_warboss()
	for child in get_children():
		if child.has_meta("batch"):
			child.queue_free()

func reinforce(amount: int, point: Vector2 = Vector2.INF) -> int:
	if not running:
		return 0
	var added := mini(amount, capacity - target)
	target += added
	for i in added:
		queue.append(Units.GOBLIN)
	if point != Vector2.INF:
		for i in added:
			extra_spawns.append(point + Vector2.from_angle(i * 2.4) * sqrt(i) * 6.0)
	return added

func _setup_drawing() -> void:
	var sprite: Texture2D = preload("res://goblin.png")
	var quad := QuadMesh.new()
	quad.size = Vector2(sprite_width, sprite_width * sprite.get_height() / float(sprite.get_width()))
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_2D
	batch.mesh = quad
	batch.instance_count = capacity
	var identity := PackedFloat32Array()
	identity.resize(capacity * 8)
	for i in capacity:
		identity[i * 8] = 1.0
		identity[i * 8 + 5] = 1.0
	batch.buffer = identity
	batch.custom_aabb = AABB(Vector3(0, 0, -10), Vector3(map.x, map.y, 20))
	multimesh = batch
	texture = sprite
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://swarm_draw.gdshader")
	mat.set_shader_parameter("state_tex", out_tex)
	material = mat
	mat.set_shader_parameter("kind_tex", kind_tex)
	for extra in [[1, Units.TANK_ORC, "res://tank_orc.png"], [2, Units.GOBLIN_ARCHER, "res://goblin_archer.png"]]:
		var tex := load(str(Units.get_definition(extra[1]).get("texture_path", extra[2]))) as Texture2D
		if tex == null:
			continue
		var mesh := QuadMesh.new()
		mesh.size = Vector2(sprite_width, sprite_width * tex.get_height() / float(tex.get_width()))
		var other: MultiMesh = batch.duplicate()
		other.mesh = mesh
		other.buffer = identity
		var node := MultiMeshInstance2D.new()
		node.set_meta("batch", true)
		node.multimesh = other
		node.texture = tex
		node.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var m2 := mat.duplicate() as ShaderMaterial
		m2.set_shader_parameter("my_kind", extra[0])
		node.material = m2
		add_child(node)

func _texture(size: Vector2i, usage: int, data: PackedByteArray) -> RID:
	var f := RDTextureFormat.new()
	f.width = size.x
	f.height = size.y
	f.format = RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT
	f.usage_bits = usage | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	var rid := rd.texture_create(f, RDTextureView.new(), [data])
	rids.append(rid)
	return rid

func _buffer(data: PackedByteArray) -> RID:
	var rid := rd.storage_buffer_create(data.size(), data)
	rids.append(rid)
	return rid

func _uniform(binding: int, type: int, ids: Array) -> RDUniform:
	var u := RDUniform.new()
	u.binding = binding
	u.uniform_type = type
	for id in ids:
		u.add_id(id)
	return u

func _zeros(bytes: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(bytes)
	return b

func _init_gpu(field: PackedByteArray, tex: Texture2DRD, cap: int) -> void:
	rd = RenderingServer.get_rendering_device()
	var file: RDShaderFile = load("res://swarm_sim.glsl")
	shader = rd.shader_create_from_spirv(file.get_spirv())
	pipeline = rd.compute_pipeline_create(shader)

	var rows := ceili(cap / float(TEX_W))
	var offscreen := PackedFloat32Array()
	offscreen.resize(TEX_W * rows * 4)
	offscreen.fill(-100000.0)
	field_tex = _texture(_field_size(), 0, field)
	var out_rid := _texture(Vector2i(TEX_W, rows), RenderingDevice.TEXTURE_USAGE_STORAGE_BIT, offscreen.to_byte_array())

	var sampler_state := RDSamplerState.new()
	sampler_state.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	sampler_state.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	var sampler := rd.sampler_create(sampler_state)
	rids.append(sampler)

	state_buf = _buffer(_zeros(cap * 16))
	health_buf = _buffer(_zeros(cap * 4))
	unit_buf = _buffer(_zeros(cap * 32))
	event_buf = _buffer(_zeros(MAX_EVENTS * 32))
	result_buf = _buffer(_zeros(MAX_EVENTS * 16))
	stats_buf = _buffer(_zeros(44))
	var buffers := {
		0: state_buf, 1: _buffer(_zeros(cap * 8)), 2: _buffer(_zeros(cap * 8)),
		3: _buffer(_zeros(grid.x * grid.y * 4)), 4: _buffer(_zeros(cap * 4)),
		7: health_buf, 8: event_buf, 9: _buffer(_zeros(MAX_EVENTS * 4)),
		10: result_buf, 11: stats_buf, 12: unit_buf,
	}
	var uniforms: Array[RDUniform] = []
	for binding in buffers:
		uniforms.append(_uniform(binding, RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, [buffers[binding]]))
	uniforms.append(_uniform(5, RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, [sampler, field_tex]))
	uniforms.append(_uniform(6, RenderingDevice.UNIFORM_TYPE_IMAGE, [out_rid]))
	uniform_set = rd.uniform_set_create(uniforms, shader, 0)
	tex.texture_rd_rid = out_rid

## Returns the latest known target near center, or Vector2.INF. Answers lag a few frames.
func query_nearest(key: Variant, center: Vector2, radius: float) -> Vector2:
	if not asked.has(key) and pending.size() < MAX_EVENTS:
		asked[key] = true
		pending.append([0, center, radius, 0.0, key])
	var a = answers.get(key)
	if a == null or Engine.get_physics_frames() - a[1] > 8:
		return Vector2.INF
	answers.erase(key)  # one shot per answer
	return a[0]

func hit_nearest(center: Vector2, radius: float, damage: float) -> void:
	pending.append([1, center, radius, damage, null])

func hit_area(center: Vector2, radius: float, damage: float, mode := 2, dir := Vector2.ZERO, cos_half := -1.0) -> void:
	pending.append([mode, center, radius, damage, null, dir, cos_half])

func _physics_process(delta: float) -> void:
	if not ready_to_run or not running:
		return
	tick += 1
	# feed goblins in over time
	var first := spawned
	var n := mini(target - spawned, maxi(2, target / 300))
	var new_state := PackedFloat32Array()
	var new_health := PackedFloat32Array()
	for k in n:
		var p: Vector2 = spawn_points[spawned % spawn_points.size()]
		if not extra_spawns.is_empty():
			p = extra_spawns.pop_back()
		var type: int = queue[spawned]
		var def: Dictionary = Units.get_definition(type)
		new_state.append_array([p.x, p.y, 0.0, 0.0])
		new_health.append(float(def.get("max_health", 1.0)) + unit_health - 1.0)
		slot_type[spawned] = type
		slot_pos[spawned] = p
		slot_alive[spawned] = 1
		_write_unit(spawned, p, 0)
		var visual := int(def.get("visual_id", 0))
		var kind := 1 if visual == Units.VISUAL_TANK_ORC else (2 if visual == Units.VISUAL_GOBLIN_ARCHER else 0)
		kind_image.set_pixel(spawned % TEX_W, spawned / TEX_W, Color(kind / 255.0, 0, 0))
		if type == Units.SAPPER or type == Units.GOBLIN_ARCHER:
			specials[spawned] = {"scan": 0.0, "cool": randf_range(0.15, 0.7), "fuse": -1.0, "aim": Vector2.INF, "mode": 0}
			if type == Units.SAPPER:
				sapper_count += 1
		spawned += 1
	if n > 0:
		kind_tex.update(kind_image)
	_update_victory_rush(delta)
	_update_specials(delta)
	_update_engagement(delta)
	_update_warboss_move(delta)
	_update_banner(delta)
	_fight_humans(delta)
	if not ready_to_run or not running:
		return

	var batch := pending.slice(0, MAX_EVENTS)
	pending = pending.slice(batch.size())
	var bytes := _zeros(MAX_EVENTS * 32)
	var keys := []
	for e in batch.size():
		var o := e * 32
		bytes.encode_float(o, batch[e][1].x)
		bytes.encode_float(o + 4, batch[e][1].y)
		bytes.encode_float(o + 8, batch[e][2])
		bytes.encode_float(o + 12, batch[e][3])
		bytes.encode_u32(o + 16, batch[e][0])
		if batch[e].size() > 5:
			bytes.encode_float(o + 20, batch[e][6])
			bytes.encode_float(o + 24, batch[e][5].x)
			bytes.encode_float(o + 28, batch[e][5].y)
		keys.append(batch[e][4])
		if batch[e][4] != null:
			asked.erase(batch[e][4])
	var queued := writes
	writes = []
	RenderingServer.call_on_render_thread(func():
		for w in queued:
			rd.buffer_update(unit_buf if w[0] == 0 else (health_buf if w[0] == 1 else state_buf), w[1], w[2].size(), w[2]))
	RenderingServer.call_on_render_thread(_step.bind(delta, bytes, keys, first,
		new_state.to_byte_array(), new_health.to_byte_array(), spawned, generation, tick % READ_EVERY == 0))

func _step(delta: float, events: PackedByteArray, keys: Array, first: int, new_state: PackedByteArray,
		new_health: PackedByteArray, units: int, gen: int, read_positions: bool) -> void:
	if not new_state.is_empty():
		rd.buffer_update(state_buf, first * 16, new_state.size(), new_state)
		rd.buffer_update(health_buf, first * 4, new_health.size(), new_health)
	rd.buffer_update(event_buf, 0, events.size(), events)
	var list := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(list, pipeline)
	rd.compute_list_bind_uniform_set(list, uniform_set, 0)
	for stage in 6:
		var push := _zeros(80)
		push.encode_u32(0, units)
		push.encode_u32(4, stage)
		push.encode_u32(8, grid.x)
		push.encode_u32(12, grid.y)
		push.encode_float(16, map.x)
		push.encode_float(20, map.y)
		push.encode_float(24, delta)
		push.encode_float(28, speed)
		push.encode_float(32, navigation.gate_position.x)
		push.encode_float(36, navigation.gate_position.y)
		push.encode_float(40, navigation.gate_half_width)
		push.encode_u32(44, keys.size())
		push.encode_float(48, banner_pos.x)
		push.encode_float(52, banner_pos.y)
		push.encode_float(56, banner_radius if banner_time > 0.0 else 0.0)
		push.encode_float(64, warboss_pos.x)
		push.encode_float(68, warboss_pos.y)
		push.encode_float(72, warboss_radius if warboss_active else 0.0)
		rd.compute_list_set_push_constant(list, push, push.size())
		var items := units
		if stage == 0:
			items = maxi(grid.x * grid.y, MAX_EVENTS)
		elif stage == 5:
			items = MAX_EVENTS
		rd.compute_list_dispatch(list, maxi(1, ceili(items / 64.0)), 1, 1)
		rd.compute_list_add_barrier(list)
	rd.compute_list_end()
	if not keys.is_empty():
		rd.buffer_get_data_async(result_buf, _on_results.bind(keys, gen))
	rd.buffer_get_data_async(stats_buf, _on_stats.bind(gen))
	if read_positions and units > 0:
		var request_frame := Engine.get_physics_frames()
		rd.buffer_get_data_async(state_buf, _on_state.bind(gen, request_frame), 0, units * 16)

func _on_results(data: PackedByteArray, keys: Array, gen: int) -> void:
	if gen != generation:
		return
	for e in keys.size():
		if keys[e] != null and data.decode_float(e * 16 + 8) > 0.5:
			var p := Vector2(data.decode_float(e * 16), data.decode_float(e * 16 + 4))
			answers[keys[e]] = [p, Engine.get_physics_frames()]

func _on_stats(data: PackedByteArray, gen: int) -> void:
	if gen != generation:
		return
	var k := data.decode_u32(0)
	var g := data.decode_u32(4)
	var damage := data.decode_u32(8)
	var new_kills := k - seen_kills
	var new_gate := g - seen_gate
	var new_damage := (damage - seen_gate_damage) / 100.0
	seen_kills = k
	seen_gate = g
	seen_gate_damage = damage
	var by_type := {}
	for t in 8:
		var total := data.decode_u32(12 + t * 4)
		if total > seen_types[t]:
			by_type[t] = total - seen_types[t]
			seen_types[t] = total
	if new_kills > 0:
		killed.emit(new_kills)
		kingdom_units_killed.emit(by_type)
	if new_gate > 0:
		gate_hits.emit(new_damage, new_gate)
	# A gate hit can end the raid and clear the swarm. During victory rush we
	# deliberately suppress this so the horde can keep flowing toward the
	# breach for a few seconds before the result panel appears.
	if gen == generation and running and target > 0 and k + g + self_deaths >= target and not victory_rush_active:
		running = false
		count = 0
		positions.clear()
		uids.clear()
		buckets.clear()
		exhausted.emit()

func _on_state(data: PackedByteArray, gen: int, request_frame: int) -> void:
	if gen != generation or not running or request_frame < last_state_readback_frame:
		return
	var values := data.to_float32_array()
	var dead := PackedVector2Array()
	positions.clear()
	uids.clear()
	buckets.clear()
	for i in values.size() / 4:
		if slot_alive[i] == 0:
			continue
		var p := Vector2(values[i * 4], values[i * 4 + 1])
		var velocity := Vector2(values[i * 4 + 2], values[i * 4 + 3])
		if p.x < -50000.0:
			slot_alive[i] = 0
			if specials.has(i):
				specials.erase(i)
				if slot_type[i] == Units.SAPPER:
					sapper_count -= 1
					_explode(slot_pos[i])
			if slot_pos[i].x < navigation.gate_position.x - 30.0:
				dead.append(slot_pos[i])
			continue
		slot_pos[i] = p
		if i < slot_velocities.size():
			slot_velocities[i] = velocity
		positions.append(p)
		uids.append(i)
		var key := Vector2i(p / BUCKET)
		if not buckets.has(key):
			buckets[key] = []
		buckets[key].append(i)
	count = positions.size()
	last_state_readback_frame = request_frame
	if not dead.is_empty():
		fallen.emit(dead)

# --- Queries used by HumanArmy, wardens, soldiers and Main ---
func _near(center: Vector2, radius: float) -> Array:
	var found := []
	var a := Vector2i((center - Vector2(radius, radius)) / BUCKET)
	var b := Vector2i((center + Vector2(radius, radius)) / BUCKET)
	for y in range(a.y, b.y + 1):
		for x in range(a.x, b.x + 1):
			for i in buckets.get(Vector2i(x, y), []):
				if slot_pos[i].distance_squared_to(center) <= radius * radius:
					found.append(i)
	return found

func nearest_uid_in_radius(center: Vector2, radius: float) -> int:
	var best := -1
	var best_d := INF
	for i in _near(center, radius):
		var d := center.distance_squared_to(slot_pos[i])
		if d < best_d:
			best = i
			best_d = d
	return best

func goblin_position(uid: int) -> Vector2:
	return slot_pos[uid] if uid >= 0 and uid < spawned and slot_alive[uid] != 0 else Vector2.INF

func nearest_in_radius(center: Vector2, radius: float) -> Vector2:
	return goblin_position(nearest_uid_in_radius(center, radius))

func most_attractive_in_radius(center: Vector2, radius: float) -> Vector2:
	return nearest_in_radius(center, radius)

func best_gate_threat_uid(center: Vector2, radius: float, _spawn: Vector2, gate: Vector2) -> int:
	var best := -1
	var best_d := INF
	for i in _near(center, radius):
		var d := gate.distance_squared_to(slot_pos[i])
		if d < best_d:
			best = i
			best_d = d
	return best

func count_in_radius(center: Vector2, radius: float) -> int:
	return _near(center, radius).size()

func damage_goblin(uid: int, damage: float, one_shot := false, _credit := false) -> bool:
	var p := goblin_position(uid)
	if p == Vector2.INF:
		return false
	hit_nearest(p, 16.0, -damage if one_shot else damage)
	return true

func _in_cone(center: Vector2, p: Vector2, dir: Vector2, cos_half: float) -> bool:
	return center.distance_squared_to(p) <= 1.0 or center.direction_to(p).dot(dir) >= cos_half

func best_arc_direction(center: Vector2, radius: float, half_angle: float, preferred := Vector2.ZERO) -> Vector2:
	var found := _near(center, radius)
	var best := Vector2.INF
	var best_score := 0.0
	for k in 16:
		var dir := Vector2.from_angle(preferred.angle() + TAU * k / 16.0)
		var score := 0.0
		for i in found:
			if _in_cone(center, slot_pos[i], dir, cos(half_angle)):
				score += float(Units.get_definition(slot_type[i]).get("aggro_weight", 1.0))
		if score > best_score:
			best_score = score
			best = dir
	return best

func damage_arc(center: Vector2, dir: Vector2, radius: float, half: float, damage: float, max_targets := -1, one_shot := false, _credit := false) -> int:
	var aim := dir.normalized()
	var found := _near(center, radius).filter(func(i): return _in_cone(center, slot_pos[i], aim, cos(half)))
	var amount := -damage if one_shot else damage
	if found.is_empty():
		return 0
	if max_targets < 0:
		hit_area(center, radius, amount, 4, aim, cos(half))
		return found.size()
	found.sort_custom(func(x, y): return center.distance_squared_to(slot_pos[x]) < center.distance_squared_to(slot_pos[y]))
	for i in found.slice(0, max_targets):
		hit_nearest(slot_pos[i], 8.0, amount)
	return mini(found.size(), max_targets)

## Select the densest local group, then lead it using the compute shader's
## velocity readback. This mirrors SwarmCPU.predict_dense_cluster().
func predict_dense_cluster(lead_seconds: float, search_radius: float = 104.0, sample_budget: int = 32) -> Dictionary:
	if not running or count <= 0:
		return {}
	var safe_radius := maxf(24.0, search_radius)
	var stride := maxi(1, ceili(float(count) / float(maxi(1, sample_budget))))
	var best_center := Vector2.INF
	var best_density := 0
	for i in range(0, positions.size(), stride):
		var candidate := positions[i]
		var density := count_in_radius(candidate, safe_radius)
		if density > best_density:
			best_density = density
			best_center = candidate
	if best_center == Vector2.INF or best_density <= 0:
		return {}
	var position_sum := Vector2.ZERO
	var velocity_sum := Vector2.ZERO
	var members := 0
	for index in _near(best_center, safe_radius):
		position_sum += slot_pos[index]
		if index < slot_velocities.size():
			velocity_sum += slot_velocities[index]
		members += 1
	if members <= 0:
		return {}
	var current_center := position_sum / float(members)
	var average_velocity := (velocity_sum / float(members)).limit_length(132.0)
	var readback_age := 0.0
	if last_state_readback_frame > 0:
		readback_age = maxf(0.0, float(Engine.get_physics_frames() - last_state_readback_frame) / float(Engine.physics_ticks_per_second))
	var lead := clampf(lead_seconds - readback_age, 0.0, 3.0)
	var predicted := current_center + average_velocity * lead
	predicted.x = clampf(predicted.x, 0.0, navigation.map_size.x - 1.0)
	predicted.y = clampf(predicted.y, 0.0, navigation.map_size.y - 1.0)
	return {
		"position": predicted,
		"current_position": current_center,
		"velocity": average_velocity,
		"count": members,
	}

## Queue Kingdom spell area damage through the GPU event buffer. Shader kills
## are reported by type through the usual Kingdom kill signal.
func apply_kingdom_area_damage(center: Vector2, radius: float, damage: float) -> int:
	var affected := count_in_radius(center, radius)
	hit_area(center, radius, damage, 2)
	return affected

func combat_damage_in_radius(center: Vector2, radius: float, max_attackers: int, human_only: bool = false, warden_only: bool = false) -> float:
	if max_attackers <= 0:
		return 0.0
	var total := 0.0
	var attackers := 0
	for i in _near(center, radius):
		if human_only and not Units.can_engage_humans(slot_type[i]):
			continue
		if warden_only and not Units.can_engage_wardens(slot_type[i]):
			continue
		var definition: Dictionary = Units.get_definition(slot_type[i])
		var damage: float = float(definition.get("combat_damage", 0.0))
		if damage <= 0.0:
			continue
		total += damage
		attackers += 1
		if attackers >= max_attackers:
			break
	return total

func _build_queue(composition: Dictionary) -> Array[int]:
	var front: Array[int] = []
	var archers := 0
	var sappers := 0
	for key in composition:
		var type := int(key)
		var amount := int(composition[key])
		if type == Units.GOBLIN_ARCHER:
			archers = amount
		elif type == Units.SAPPER:
			sappers = amount
		elif type != Units.GOBLIN and Units.has_definition(type):
			for i in mini(amount, target - front.size()):
				front.append(type)
	archers = mini(archers, target - front.size())
	sappers = mini(sappers, target - front.size() - archers)
	var rest: Array[int] = []
	for i in target - front.size() - archers - sappers:
		rest.append(Units.GOBLIN)
	# specialists are spread through the wave, behind its front
	for group in [[Units.GOBLIN_ARCHER, archers, 0.15], [Units.SAPPER, sappers, 0.25]]:
		var start := int(rest.size() * group[2])
		var span := rest.size() - start
		for i in group[1]:
			rest.insert(mini(rest.size(), start + (i + 1) * span / (group[1] + 1) + i), group[0])
	front.append_array(rest)
	return front

func _write_unit(i: int, aim: Vector2, mode: int) -> void:
	var def: Dictionary = Units.get_definition(slot_type[i])
	var traits := int(def.get("traits", 0))
	var flags: int = mode | (slot_type[i] << 8)
	if traits & Units.TRAIT_IGNORE_BANNER or slot_type[i] == Units.SAPPER:
		flags |= 1
	if slot_type[i] == Units.SAPPER:
		flags |= 8
	if traits & Units.TRAIT_ARMORED:
		flags |= 16
	var low := float(def.get("move_speed_min", 88.0))
	var high := maxf(low, float(def.get("move_speed_max", low)))
	var bytes := _zeros(32)
	bytes.encode_float(0, aim.x)
	bytes.encode_float(4, aim.y)
	bytes.encode_float(8, lerpf(low, high, fposmod(i * 0.618, 1.0)) / 88.0)
	bytes.encode_u32(12, flags)
	bytes.encode_float(16, float(def.get("gate_damage", 1.0)))
	writes.append([0, i * 32, bytes])

## Write ONLY the speed field (byte 8) for slot i. Used by the engagement
## pass so we do not clobber the aim/flags/gate_damage columns written by
## _write_unit. Speed is normalised against the 88.0 baseline the shader uses.
func _write_unit_speed_scale(i: int, scale_value: float) -> void:
	var def: Dictionary = Units.get_definition(slot_type[i])
	var low := float(def.get("move_speed_min", 88.0))
	var high := maxf(low, float(def.get("move_speed_max", low)))
	var base_speed := lerpf(low, high, fposmod(i * 0.618, 1.0))
	var bytes := _zeros(4)
	bytes.encode_float(0, (base_speed * scale_value) / 88.0)
	writes.append([0, i * 32 + 8, bytes])

## Regular Goblins can still engage ordinary towers, but ignore Wardens and
## barracks soldiers. Only units with explicit traits engage those defender types.
## Damage is capped per defender per interval so dense groups cannot vaporise a target.
func _update_engagement(delta: float) -> void:
	if defenses == null or spawned == 0:
		return
	_engage_timer -= delta
	if _engage_timer > 0.0:
		return
	_engage_timer = ENGAGE_INTERVAL
	if _engaged.size() < capacity:
		_engaged.resize(capacity)
		_engage_prev.resize(capacity)
	_engaged.fill(0)
	var defender_entries: Array = []
	for tower in defenses.towers:
		if bool(tower.alive):
			defender_entries.append([defenses.to_global(tower.pos), 26.0, "tower", tower])
	for warden in defenses.wardens:
		if bool(warden.alive):
			defender_entries.append([defenses.to_global(warden.pos), 30.0, "warden", warden])
	for soldier in defenses.soldiers:
		if bool(soldier.alive):
			defender_entries.append([defenses.to_global(soldier.pos), 22.0, "soldier", soldier])
	if defender_entries.is_empty():
		# Nobody to fight. Restore speed for anything that was previously engaged.
		for i in range(spawned):
			if slot_alive[i] == 0:
				continue
			if i < _engage_prev.size() and _engage_prev[i] != 0:
				_write_unit_speed_scale(i, 1.0)
				_engage_prev[i] = 0
		return
	for entry in defender_entries:
		var world_center: Vector2 = entry[0]
		var local_center: Vector2 = to_local(world_center)
		var radius: float = entry[1]
		var defender_kind: String = String(entry[2])
		var human_only: bool = defender_kind == "soldier"
		var warden_only: bool = defender_kind == "warden"
		var nearby := _near(local_center, radius)
		if nearby.is_empty():
			continue
		var damage_sum := 0.0
		var attacker_count := 0
		for uid in nearby:
			if human_only and not Units.can_engage_humans(slot_type[uid]):
				continue
			if warden_only and not Units.can_engage_wardens(slot_type[uid]):
				continue
			var engagement_flag: int = ENGAGE_FLAG_HUMAN if human_only else ENGAGE_FLAG_STRUCTURE
			_engaged[uid] = int(_engaged[uid]) | engagement_flag
			if attacker_count >= ENGAGE_MAX_ATTACKERS_PER_DEFENDER:
				continue
			var definition: Dictionary = Units.get_definition(slot_type[uid])
			damage_sum += float(definition.get("combat_damage", 0.0))
			attacker_count += 1
		if damage_sum > 0.0:
			var defender_target: Dictionary = entry[3]
			var damage_amount: float = damage_sum * ENGAGE_INTERVAL
			if human_only:
				defenses.damage_soldier_target(defender_target, damage_amount)
			elif warden_only:
				defenses.damage_warden_target(defender_target, damage_amount)
			else:
				defenses.damage_tower_target(defender_target, damage_amount)
	# Flip speed writes only when the engaged/not-engaged state changes so we
	# do not spam buffer updates for goblins that are already engaged.
	for i in range(spawned):
		if slot_alive[i] == 0:
			continue
		var engagement_flags: int = int(_engaged[i])
		var previous_flags: int = int(_engage_prev[i])
		if engagement_flags != previous_flags:
			var scale_value: float = HUMAN_ENGAGE_SPEED_SCALE if (engagement_flags & ENGAGE_FLAG_HUMAN) != 0 else (ENGAGE_SPEED_SCALE if engagement_flags != 0 else 1.0)
			_write_unit_speed_scale(i, scale_value)
			_engage_prev[i] = engagement_flags

func _update_victory_rush(delta: float) -> void:
	if not victory_rush_active:
		return
	victory_rush_time -= delta
	if victory_rush_time <= 0.0:
		victory_rush_active = false
		victory_rush_time = 0.0
		victory_rush_ended.emit(victory_rush_bonus_count)

## Called by Main when the gate falls. Counts living goblins, keeps the horde
## moving for `duration` seconds so the breach does not look like a freeze-frame,
## then emits victory_rush_ended with the bonus count.
func start_victory_rush(duration: float = 3.0) -> void:
	if not running or victory_rush_active:
		return
	victory_rush_active = true
	victory_rush_duration = maxf(0.5, duration)
	victory_rush_time = victory_rush_duration
	victory_rush_bonus_count = 0
	for i in range(spawned):
		if slot_alive[i] != 0:
			victory_rush_bonus_count += 1

func is_victory_rush_active() -> bool:
	return victory_rush_active

func _update_specials(delta: float) -> void:
	if defenses == null:
		return
	for i in specials.keys():
		if not specials.has(i):
			continue
		var u: Dictionary = specials[i]
		var p := slot_pos[i]
		var mode := 0
		u.scan -= delta
		u.cool -= delta
		if slot_type[i] == Units.SAPPER:
			if u.scan <= 0.0 and u.fuse < 0.0:
				u.scan = SAPPER_SCAN_INTERVAL
				var t: Vector2 = defenses.nearest_sapper_target(to_global(p))
				u.aim = to_local(t) if t != Vector2.INF else Vector2.INF
			if u.fuse < 0.0 and u.aim != Vector2.INF and p.distance_to(u.aim) <= SAPPER_FUSE_START_RADIUS + 8.0:
				u.fuse = SAPPER_FUSE_DURATION
			if u.fuse >= 0.0:
				mode = 2
				u.fuse -= delta
				if u.fuse < 0.0:
					_blow_up(i)
					continue
			elif u.aim != Vector2.INF:
				mode = 4
		else:
			if u.scan <= 0.0:
				u.scan = ARCHER_SCAN_INTERVAL
				var t: Vector2 = defenses.nearest_archer_target(to_global(p), ARCHER_RANGE)
				u.aim = to_local(t) if t != Vector2.INF else Vector2.INF
			if u.aim != Vector2.INF and p.distance_to(u.aim) <= ARCHER_RANGE:
				mode = 2
				if u.cool <= 0.0:
					defenses.goblin_archer_shot(to_global(p), to_global(u.aim), ARCHER_DAMAGE)
					u.cool = ARCHER_ATTACK_INTERVAL
		if mode != u.mode or mode == 4:
			u.mode = mode
			_write_unit(i, u.aim if u.aim != Vector2.INF else p, mode)

# removes a sapper from the CPU side, then explodes it
func _blow_up(i: int) -> void:
	specials.erase(i)
	slot_alive[i] = 0
	sapper_count -= 1
	self_deaths += 1
	var dead := PackedFloat32Array([0.0]).to_byte_array()
	writes.append([1, i * 4, dead])
	fallen.emit(PackedVector2Array([slot_pos[i]]))
	_explode(slot_pos[i])

func _explode(p: Vector2) -> void:
	if defenses != null:
		defenses.rock_impact(to_global(p), SAPPER_EXPLOSION_RADIUS, SAPPER_EXPLOSION_DAMAGE, 0.0)
	hit_area(p, SAPPER_EXPLOSION_RADIUS, SAPPER_EXPLOSION_DAMAGE, 3)

func detonate_sappers() -> int:
	var n := 0
	for i in specials.keys():
		if running and slot_type[i] == Units.SAPPER:
			_blow_up(i)
			n += 1
	return n

func place_banner(point: Vector2, duration: float, radius := 190.0) -> void:
	if not running:
		return
	banner_pos = point
	banner_duration = maxf(0.1, duration)
	banner_time = banner_duration
	banner_radius = maxf(40.0, radius)
	navigation.build_rally_field(point)
	# Fast path: reuse the cached base field and only recompute the rally
	# column inside banner_radius. Before this every banner place/expire
	# re-sampled the whole map and froze for 100-200ms.
	_rebuild_field_for_banner()

func _update_banner(delta: float) -> void:
	if banner_time <= 0.0:
		return
	banner_time = maxf(0.0, banner_time - delta)
	if banner_time <= 0.0:
		navigation.clear_rally_field()
		_rebuild_field_for_banner()

func _update_warboss_move(delta: float) -> void:
	if not warboss_active:
		return
	prev_warboss_pos = warboss_pos
	warboss_time -= delta
	warboss_swing = maxf(0.0, warboss_swing - delta)
	if warboss_time <= 0.0:
		end_warboss(false)
		return
	var flow: Vector2 = navigation.flow_at(warboss_pos)
	if flow.length_squared() < 0.01:
		flow = navigation.gate_position - warboss_pos
	warboss_pos = _move_warboss(warboss_pos, flow.normalized() * WARBOSS_SPEED * delta, WARBOSS_HIT_RADIUS)
	var gate: Vector2 = navigation.gate_position
	if warboss_swing <= 0.0 and warboss_pos != prev_warboss_pos:
		warboss_facing = prev_warboss_pos.direction_to(warboss_pos)
	if absf(warboss_pos.y - gate.y) <= navigation.gate_half_width + 12.0 and warboss_pos.x >= gate.x - 27.0:
		warboss_pos.x = gate.x - 26.0
		warboss_smash_timer += delta
		if warboss_smash_timer >= WARBOSS_SMASH_INTERVAL:
			warboss_smash_timer = 0.0
			trigger_warboss_swing(Vector2.RIGHT)
			gate_hits.emit(1.0, 1)

func _fight_humans(delta: float) -> void:
	human_timer -= delta
	if human_timer > 0.0 or human_army == null or not human_army.running:
		return
	human_timer = 0.82
	var has_human_combatant := false
	for i in range(spawned):
		if slot_alive[i] != 0 and Units.can_engage_humans(slot_type[i]):
			has_human_combatant = true
			break
	if not has_human_combatant:
		return
	for j in human_army.count:
		if human_army.alive[j] == 0:
			continue
		var at: Vector2 = to_local(human_army.to_global(human_army.positions[j]))
		var damage := combat_damage_in_radius(at, 23.0, 3, true)
		if damage > 0.0:
			var uid: int = human_army.nearest_uid_in_radius(human_army.positions[j], 1.0)
			if uid >= 0:
				human_army.damage_uid(uid, damage)

func _process(_delta: float) -> void:
	if fx != null:
		fx.queue_redraw()

func _ready() -> void:
	if ResourceLoader.exists("res://warboss.png"):
		warboss_texture = load("res://warboss.png") as Texture2D
	_bind_fx_overlay()

func _draw_overlay(canvas: CanvasItem) -> void:
	for i in specials:
		if slot_type[i] == Units.SAPPER:
			canvas.draw_rect(Rect2(slot_pos[i] - Vector2(4, 4), Vector2(8, 7)), Color("b66a35"))
			if specials[i].fuse >= 0.0:
				canvas.draw_arc(slot_pos[i], SAPPER_EXPLOSION_RADIUS, 0.0, TAU, 48, Color(1.0, 0.32, 0.1, 0.5), 1.8)
	if banner_time > 0.0:
		_draw_banner_world(canvas)
	if warboss_active:
		_draw_warboss_world(canvas)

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
	canvas.draw_circle(p + Vector2(3, 6), 20.0, Color(0.05, 0.07, 0.05, 0.45))
	if warboss_texture != null:
		var h := WARBOSS_SPRITE_HEIGHT
		var w := h * float(warboss_texture.get_width()) / maxf(1.0, float(warboss_texture.get_height()))
		# Draw centred on p, sprite facing right natively. Flip horizontally
		# when the boss is moving left so it reads as facing its travel direction.
		var flip := warboss_facing.x < 0.0
		var rect := Rect2(p + Vector2(-w * 0.5, -h * 0.5), Vector2(w, h))
		if flip:
			canvas.draw_set_transform(p, 0.0, Vector2(-1.0, 1.0))
			canvas.draw_texture_rect(warboss_texture, rect, false)
			canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		else:
			canvas.draw_texture_rect(warboss_texture, rect, false)
	else:
		# Fallback to the original procedural boss if the sprite is missing.
		canvas.draw_circle(p, 34.0, Color(Color("c45b3b"), 0.12 + 0.04 * sin(t * 4.0)))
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

func process_pending_sapper_explosions() -> void:
	pass

func _exit_tree() -> void:
	clear_swarm()

func _free_gpu() -> void:
	if rd == null:
		return
	out_tex.texture_rd_rid = RID()
	rd.free_rid(shader)
	for rid in rids:
		rd.free_rid(rid)
	rids.clear()
