extends MultiMeshInstance2D
## GPU movement + crowding. Needs the Forward+ or Mobile renderer.
## Put it beside NavigationField, like Swarm.gd.

const TEX_W := 256
const CELL := 11.0        # one goblin diameter (radius 5.5)
const FIELD_CELL := 4.0   # resolution of the flow/wall texture
const MAX_EVENTS := 128

signal gate_hits(damage: float, units: int)
signal killed(amount: int)
signal exhausted
# declared so existing connections don't fail; not emitted yet
signal fallen(points: PackedVector2Array)
signal warboss_ended(fell: bool)
signal kingdom_units_killed(unit_counts: Dictionary)

@export var unit_health := 1.0

@export var unit_count := 30000
@export var speed := 88.0
@export var sprite_width := 22.0

@onready var navigation = $"../NavigationField"

var rd: RenderingDevice
var shader: RID
var pipeline: RID
var uniform_set: RID
var rids: Array[RID] = []
var field_tex: RID
var grid := Vector2i.ZERO
var map := Vector2.ZERO
var ready_to_run := false
var running := true
var event_buf: RID
var result_buf: RID
var stats_buf: RID
var pending: Array = []   # [mode, pos, radius, damage, key]
var asked := {}           # keys waiting to be sent
var answers := {}         # key -> [position, physics frame]
var seen_kills := 0
var seen_gate := 0

# Not ported yet, so wardens and soldiers stay idle
var warboss_active := false
var warboss_pos := Vector2.ZERO
var last_deaths := 0

func _ready() -> void:
	map = Vector2(navigation.map_size)
	grid = Vector2i((map / CELL).ceil())
	var start := _spawn_points()  # target IDs are 16-bit
	unit_count = start.size()
	if unit_count == 0:
		push_error("No walkable spawn points")
		return
	var out_tex := Texture2DRD.new()
	_setup_drawing(out_tex)
	RenderingServer.call_on_render_thread(_init_gpu.bind(start, _field_bytes(), out_tex))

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
	return points.slice(0, mini(unit_count, 65535))

func _field_size() -> Vector2i:
	return Vector2i((map / FIELD_CELL).ceil())

func _field_bytes() -> PackedByteArray:
	var size := _field_size()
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
	return data.to_byte_array()

## Call after walls or blockers change.
func rebuild_field() -> void:
	var bytes := _field_bytes()
	RenderingServer.call_on_render_thread(func(): rd.texture_update(field_tex, 0, bytes))

func _setup_drawing(out_tex: Texture2DRD) -> void:
	var sprite: Texture2D = preload("res://goblin.png")
	var quad := QuadMesh.new()
	quad.size = Vector2(sprite_width, sprite_width * sprite.get_height() / float(sprite.get_width()))
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_2D
	batch.mesh = quad
	batch.instance_count = unit_count
	var identity := PackedFloat32Array()
	identity.resize(unit_count * 8)
	for i in unit_count:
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

func _init_gpu(start: Array, field: PackedByteArray, out_tex: Texture2DRD) -> void:
	rd = RenderingServer.get_rendering_device()
	var file: RDShaderFile = load("res://swarm_sim.glsl")
	shader = rd.shader_create_from_spirv(file.get_spirv())
	pipeline = rd.compute_pipeline_create(shader)

	var state := PackedFloat32Array()
	state.resize(unit_count * 4)
	for i in unit_count:
		state[i * 4] = start[i].x
		state[i * 4 + 1] = start[i].y
	var rows := ceili(unit_count / float(TEX_W))
	var initial := state.to_byte_array()
	var padded := initial.duplicate()
	padded.resize(TEX_W * rows * 16)

	field_tex = _texture(_field_size(), 0, field)
	var out_rid := _texture(Vector2i(TEX_W, rows), RenderingDevice.TEXTURE_USAGE_STORAGE_BIT, padded)

	var sampler_state := RDSamplerState.new()
	sampler_state.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	sampler_state.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	var sampler := rd.sampler_create(sampler_state)
	rids.append(sampler)

	var buffers := [
		_buffer(initial),                        # 0 position + velocity
		_buffer(_zeros(unit_count * 8)),         # 1 predicted position
		_buffer(_zeros(unit_count * 8)),         # 2 corrected position
		_buffer(_zeros(grid.x * grid.y * 4)),    # 3 first unit in each cell
		_buffer(_zeros(unit_count * 4)),         # 4 next unit in same cell
	]
	var hp := PackedFloat32Array()
	hp.resize(unit_count)
	hp.fill(unit_health)
	event_buf = _buffer(_zeros(MAX_EVENTS * 32))
	result_buf = _buffer(_zeros(MAX_EVENTS * 16))
	stats_buf = _buffer(_zeros(8))
	var extra := {7: _buffer(hp.to_byte_array()), 8: event_buf,
		9: _buffer(_zeros(MAX_EVENTS * 4)), 10: result_buf, 11: stats_buf}
	var uniforms: Array[RDUniform] = []
	for i in buffers.size():
		uniforms.append(_uniform(i, RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, [buffers[i]]))
	uniforms.append(_uniform(5, RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, [sampler, field_tex]))
	uniforms.append(_uniform(6, RenderingDevice.UNIFORM_TYPE_IMAGE, [out_rid]))
	for binding in extra:
		uniforms.append(_uniform(binding, RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, [extra[binding]]))
	uniform_set = rd.uniform_set_create(uniforms, shader, 0)
	out_tex.texture_rd_rid = out_rid
	ready_to_run = true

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

func hit_area(center: Vector2, radius: float, damage: float) -> void:
	pending.append([2, center, radius, damage, null])

func _physics_process(delta: float) -> void:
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
		keys.append(batch[e][4])
		if batch[e][4] != null:
			asked.erase(batch[e][4])
	RenderingServer.call_on_render_thread(_step.bind(delta, bytes, keys))

func _step(delta: float, events: PackedByteArray, keys: Array) -> void:
	rd.buffer_update(event_buf, 0, events.size(), events)
	var list := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(list, pipeline)
	rd.compute_list_bind_uniform_set(list, uniform_set, 0)
	for stage in 6:
		var push := _zeros(48)
		push.encode_u32(0, unit_count)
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
		rd.compute_list_set_push_constant(list, push, push.size())
		var items := unit_count
		if stage == 0:
			items = maxi(grid.x * grid.y, MAX_EVENTS)
		elif stage == 5:
			items = MAX_EVENTS
		rd.compute_list_dispatch(list, ceili(items / 64.0), 1, 1)
		rd.compute_list_add_barrier(list)
	rd.compute_list_end()
	if not keys.is_empty():
		rd.buffer_get_data_async(result_buf, _on_results.bind(keys))
	rd.buffer_get_data_async(stats_buf, _on_stats)

func _on_results(data: PackedByteArray, keys: Array) -> void:
	for e in keys.size():
		if keys[e] != null and data.decode_float(e * 16 + 8) > 0.5:
			var p := Vector2(data.decode_float(e * 16), data.decode_float(e * 16 + 4))
			answers[keys[e]] = [p, Engine.get_physics_frames()]

func _on_stats(data: PackedByteArray) -> void:
	var k := data.decode_u32(0)
	var g := data.decode_u32(4)
	if k > seen_kills:
		killed.emit(k - seen_kills)
	if g > seen_gate:
		gate_hits.emit(float(g - seen_gate), g - seen_gate)
	var finished := k + g == unit_count and seen_kills + seen_gate < unit_count
	seen_kills = k
	seen_gate = g
	if finished:
		exhausted.emit()

# --- Stand-ins for the parts of Swarm.gd not ported yet ---
func start_raid(_amount := 0, _speed := 1.0, _hp := 0, _bite := 0, _composition := {}) -> void:
	running = true

func stop_raid() -> void:
	running = false

func nearest_uid_in_radius(_c: Vector2, _r: float) -> int:
	return -1

func goblin_position(_uid: int) -> Vector2:
	return Vector2.INF

func nearest_in_radius(_c: Vector2, _r: float) -> Vector2:
	return Vector2.INF

func most_attractive_in_radius(_c: Vector2, _r: float) -> Vector2:
	return Vector2.INF

func best_arc_direction(_c: Vector2, _r: float, _a: float, _p := Vector2.ZERO) -> Vector2:
	return Vector2.INF

func damage_arc(_c: Vector2, _d: Vector2, _r: float, _a: float, _dmg: float, _max := -1, _one := false, _credit := false) -> int:
	return 0

func combat_damage_in_radius(_c: Vector2, _r: float, _max: int) -> float:
	return 0.0

func damage_warboss(_amount: float) -> void:
	pass

func trigger_warboss_swing(_aim: Vector2) -> void:
	pass

func process_pending_sapper_explosions() -> void:
	pass

func _exit_tree() -> void:
	RenderingServer.call_on_render_thread(_free_gpu)

func _free_gpu() -> void:
	if rd == null:
		return
	ready_to_run = false
	rd.free_rid(shader) # also frees the pipeline and uniform set
	for rid in rids:
		rd.free_rid(rid)
