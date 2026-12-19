extends MultiMeshInstance2D

const Nav = preload("res://NavigationField.gd")
const MAX_GOBLINS := 4000

@export_range(14.0, 30.0, 1.0) var sprite_width := 22.0
const HASH_SIZE := 11.0
const CELL_LIMIT := 24

signal gate_hits(damage: int, units: int)
signal exhausted
signal fallen(points: PackedVector2Array)

@onready var navigation: Nav = $"../NavigationField"
var hash_cols := 0
var hash_rows := 0
var hash_offsets: Array[int] = []
var max_health := PackedByteArray()
var positions := PackedVector2Array()
var previous := PackedVector2Array()
var facings := PackedVector2Array()
var previous_facings := PackedVector2Array()
var cell_of := PackedInt32Array()
var velocities := PackedVector2Array()
var speeds := PackedFloat32Array()
var lanes := PackedFloat32Array()
var variants := PackedByteArray()
var health := PackedByteArray()
var knockback := PackedVector2Array()
var hash_heads := PackedInt32Array()
var hash_next := PackedInt32Array()
var instance_buffer := PackedFloat32Array()
var rng := RandomNumberGenerator.new()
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

func _ready() -> void:
	rng.seed = 721
	positions.resize(MAX_GOBLINS)
	previous.resize(MAX_GOBLINS)
	facings.resize(MAX_GOBLINS)
	previous_facings.resize(MAX_GOBLINS)
	cell_of.resize(MAX_GOBLINS)
	velocities.resize(MAX_GOBLINS)
	speeds.resize(MAX_GOBLINS)
	lanes.resize(MAX_GOBLINS)
	variants.resize(MAX_GOBLINS)
	health.resize(MAX_GOBLINS)
	max_health.resize(MAX_GOBLINS)
	knockback.resize(MAX_GOBLINS)
	hash_cols = ceili(navigation.map_size.x / HASH_SIZE)
	hash_rows = ceili(navigation.map_size.y / HASH_SIZE)
	hash_offsets = [0, 1, hash_cols - 1, hash_cols, hash_cols + 1]
	hash_heads.resize(hash_cols * hash_rows)
	hash_next.resize(MAX_GOBLINS)
	instance_buffer.resize(MAX_GOBLINS * 8)
	for i in range(MAX_GOBLINS):
		instance_buffer[i * 8] = 1.0
		instance_buffer[i * 8 + 5] = 1.0
	_setup_renderer()

func _setup_renderer() -> void:
	var quad := QuadMesh.new()
	var sprite := preload("res://goblin.png")
	quad.size = Vector2(sprite_width, sprite_width * float(sprite.get_height()) / float(sprite.get_width()))
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_2D
	batch.use_custom_data = false
	batch.mesh = quad
	batch.instance_count = MAX_GOBLINS
	batch.custom_aabb = AABB(Vector3(0, 0, -10), Vector3(navigation.map_size.x, navigation.map_size.y, 20))
	batch.visible_instance_count = 0
	multimesh = batch
	texture = preload("res://goblin.png")
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func clear_swarm() -> void:
	running = false
	count = 0
	spawned = 0
	credit = 0.0
	spawn_slot = 0
	multimesh.visible_instance_count = 0
	sim_ms = 0.0

var speed_bonus := 1.0
var hide_bonus := 0
var runner_share := 0.0
var shield_share := 0.0
var bite_bonus := 0
var runner_speed := 1.35
var runner_health := 0
var shield_health := 4
var shield_speed := 0.8

func start_raid(amount: int, speed_multiplier: float = 1.0, extra_health: int = 0, runners: float = 0.0, shields: float = 0.0, bite: int = 0, runner_speed_bonus: float = 1.35, runner_extra_health: int = 0, shield_base_health: int = 4, shield_speed_bonus: float = 0.8) -> void:
	clear_swarm()
	target = clampi(amount, 1, MAX_GOBLINS)
	speed_bonus = speed_multiplier
	hide_bonus = extra_health
	runner_share = clampf(runners, 0.0, 1.0)
	shield_share = clampf(shields, 0.0, 1.0 - runner_share)
	bite_bonus = bite
	runner_speed = runner_speed_bonus
	runner_health = runner_extra_health
	shield_health = shield_base_health
	shield_speed = shield_speed_bonus
	ball_radius = 5.5
	diameter = ball_radius * 2.0
	running = true

func stop_raid() -> void:
	running = false
	if count > 0:
		_upload_swarm(1.0)

func relocate_after_blockage() -> void:
	for i in range(count):
		if navigation._safe(positions[i], ball_radius):
			continue
		var origin := positions[i]
		var radial := origin - navigation.block_center
		if radial.length_squared() < 0.01:
			radial = Vector2.RIGHT.rotated(float(i % 16) * TAU / 16.0)
		var direction := radial.normalized()
		var found := false
		for turn in [0.0, 0.25, -0.25, 0.5, -0.5, 0.8, -0.8, 1.2, -1.2, 1.7, -1.7, PI]:
			var candidate: Vector2 = navigation.block_center + direction.rotated(turn) * (navigation.block_radius + ball_radius + 0.6)
			if navigation._safe(candidate, ball_radius):
				positions[i] = candidate
				found = true
				break
		if not found:
			positions[i] = navigation.relocate(origin)
		previous[i] = positions[i]
		velocities[i] = Vector2.ZERO

func _physics_process(delta: float) -> void:
	if not running:
		return
	var start := Time.get_ticks_usec()
	for a in range(count):
		previous[a] = positions[a]
		previous_facings[a] = facings[a]
	_rebuild_hash()
	var spawn_rate := 220.0 if target >= 1000 else 48.0
	credit = minf(credit + delta * spawn_rate, 4.0)
	while credit >= 1.0 and spawned < target:
		var p := _find_spawn()
		if p == Vector2.INF:
			break
		credit -= 1.0
		spawned += 1
		var roll := rng.randf()
		var type_id := 1 if roll < runner_share else (2 if roll < runner_share + shield_share else 0)
		variants[count] = type_id
		max_health[count] = (shield_health if type_id == 2 else (2 + (runner_health if type_id == 1 else 0))) + hide_bonus
		health[count] = max_health[count]
		knockback[count] = Vector2.ZERO
		lanes[count] = rng.randf_range(-39, 39)
		positions[count] = p
		previous[count] = p
		var initial_facing := navigation.flow_at(p).normalized()
		facings[count] = initial_facing
		previous_facings[count] = initial_facing
		velocities[count] = Vector2.ZERO
		speeds[count] = rng.randf_range(88, 110) * speed_bonus * (runner_speed if type_id == 1 else (shield_speed if type_id == 2 else 1.0))
		_hash_insert(count, p)
		count += 1

	var hits := 0
	var damage := 0
	var i := 0
	while i < count:
		var p := positions[i]
		if p.x >= navigation.gate_position.x - 17 and absf(p.y - navigation.gate_position.y) <= navigation.gate_half_width:
			hits += 1
			damage += 1 + bite_bonus
			_remove_at(i)
			continue
		var flow := navigation.flow_at(p)
		var desired := flow.rotated(lanes[i] * 0.0008) * speeds[i]
		# Goblins near a living knight stop and attack it instead of passing.
		var knight_pos := navigation.blocker_engage(p)
		if knight_pos != Vector2.INF:
			var to_knight := knight_pos - p
			if to_knight.length_squared() > 0.01:
				desired = to_knight.normalized() * speeds[i]
		var v := velocities[i].move_toward(desired, delta * 420.0)
		var next := p + (v + knockback[i]) * delta
		knockback[i] = knockback[i].move_toward(Vector2.ZERO, 230.0 * delta)
		if navigation._safe(next, ball_radius):
			p = next
		else:
			var slid := navigation.slide_step(p, next - p, ball_radius, flow)
			if slid != p:
				p = slid
			else:
				v *= 0.5
			knockback[i] *= 0.6
		positions[i] = p
		velocities[i] = v
		i += 1

	_solve_crowd()
	# Turn toward actual movement, including pushes from neighboring goblins.
	for a in range(count):
		var motion := positions[a] - previous[a]
		if motion.length_squared() > 0.25:
			var turn := clampf(facings[a].angle_to(motion), -10.0 * delta, 10.0 * delta)
			facings[a] = facings[a].rotated(turn).normalized()
	sim_ms = lerpf(sim_ms, float(Time.get_ticks_usec() - start) / 1000.0, 0.15)
	if hits > 0:
		gate_hits.emit(damage, hits)
	if running and spawned == target and count == 0:
		running = false
		multimesh.visible_instance_count = 0
		exhausted.emit()

func _find_spawn() -> Vector2:
	if target >= 1000:
		# A staggered entrance grid keeps the spawn clear under heavy load.
		for attempt in range(32):
			spawn_slot = (spawn_slot + 37) % 117
			var col := spawn_slot % 9
			var row := int(spawn_slot / 9)
			var p := navigation.spawn_position + Vector2(-40.0 + col * 11.3, (row - 6) * 11.3)
			if navigation._safe(p, ball_radius) and navigation.flow_at(p).length_squared() > 0.1 and _spawn_clear(p):
				return p
	else:
		for attempt in range(10):
			var p := navigation.spawn_position + Vector2(rng.randf_range(-26, 26), rng.randf_range(-58, 58))
			if navigation._safe(p, ball_radius) and navigation.flow_at(p).length_squared() > 0.1 and _spawn_clear(p):
				return p
	return Vector2.INF

func _remove_at(i: int) -> void:
	count -= 1
	positions[i] = positions[count]
	previous[i] = previous[count]
	facings[i] = facings[count]
	previous_facings[i] = previous_facings[count]
	velocities[i] = velocities[count]
	knockback[i] = knockback[count]
	speeds[i] = speeds[count]
	lanes[i] = lanes[count]
	variants[i] = variants[count]
	health[i] = health[count]
	max_health[i] = max_health[count]

# Tower and knight attacks: damage every goblin inside the circle.
# Returns the number of goblins that were hit.
func damage_area(center: Vector2, radius: float, damage: int) -> int:
	last_deaths = 0
	if not running or count == 0:
		return 0
	var deaths := PackedVector2Array()
	var hits := 0
	var radius_squared := radius * radius
	var i := 0
	while i < count:
		var offset := positions[i] - center
		if offset.length_squared() <= radius_squared:
			hits += 1
			health[i] = maxi(0, health[i] - damage)
			if health[i] == 0:
				deaths.append(positions[i])
				_remove_at(i)
				continue
		i += 1
	last_deaths = deaths.size()
	if not deaths.is_empty():
		fallen.emit(deaths)
	return hits

# Melee swing: hits up to max_targets goblins inside a cone toward direction.
func damage_arc(center: Vector2, direction: Vector2, radius: float, half_angle: float, damage: int, max_targets: int = 3) -> int:
	last_deaths = 0
	if not running or count == 0:
		return 0
	var radius_squared := radius * radius
	var cos_limit := cos(half_angle)
	var aim := direction.normalized()
	var picked: Array[int] = []
	var picked_d: Array[float] = []
	for i in range(count):
		var offset := positions[i] - center
		var d2 := offset.length_squared()
		if d2 > radius_squared:
			continue
		if d2 > 1.0 and aim.dot(offset) < cos_limit * sqrt(d2):
			continue
		var at := picked.size()
		while at > 0 and picked_d[at - 1] > d2:
			at -= 1
		picked.insert(at, i)
		picked_d.insert(at, d2)
		if picked.size() > max_targets:
			picked.pop_back()
			picked_d.pop_back()
	if picked.is_empty():
		return 0
	var hits := picked.size()
	var deaths := PackedVector2Array()
	picked.sort()
	for k in range(picked.size() - 1, -1, -1):
		var idx: int = picked[k]
		health[idx] = maxi(0, health[idx] - damage)
		if health[idx] == 0:
			deaths.append(positions[idx])
			_remove_at(idx)
	last_deaths = deaths.size()
	if not deaths.is_empty():
		fallen.emit(deaths)
	return hits

func nearest_in_radius(center: Vector2, radius: float) -> Vector2:
	var best := radius * radius
	var result := Vector2.INF
	for i in range(count):
		var d := center.distance_squared_to(positions[i])
		if d <= best:
			best = d
			result = positions[i]
	return result

func count_in_radius(center: Vector2, radius: float) -> int:
	var total := 0
	var radius_squared := radius * radius
	for i in range(count):
		if center.distance_squared_to(positions[i]) <= radius_squared:
			total += 1
	return total

func _hash_insert(a: int, p: Vector2) -> void:
	var x := clampi(floori(p.x / HASH_SIZE), 0, hash_cols - 1)
	var y := clampi(floori(p.y / HASH_SIZE), 0, hash_rows - 1)
	var h := y * hash_cols + x
	cell_of[a] = h
	hash_next[a] = hash_heads[h]
	hash_heads[h] = a

func _rebuild_hash() -> void:
	hash_heads.fill(-1)
	for a in range(count):
		_hash_insert(a, positions[a])

func _spawn_clear(p: Vector2) -> bool:
	var cx := clampi(floori(p.x / HASH_SIZE), 0, hash_cols - 1)
	var cy := clampi(floori(p.y / HASH_SIZE), 0, hash_rows - 1)
	for y in range(maxi(0, cy - 1), mini(hash_rows, cy + 2)):
		for x in range(maxi(0, cx - 1), mini(hash_cols, cx + 2)):
			var b := hash_heads[y * hash_cols + x]
			while b >= 0:
				if p.distance_squared_to(positions[b]) < diameter * diameter:
					return false
				b = hash_next[b]
	return true

func _solve_crowd() -> void:
	# Multiple position passes transmit pressure through a queue at narrow gates.
	var passes := 4 if count < 500 else 2
	for pass_index in range(passes):
		_rebuild_hash()
		for a in range(count):
			var h := cell_of[a]
			var cx := h % hash_cols
			var cy := int(h / hash_cols)
			for k in range(5):
				if (k == 1 or k == 4) and cx == hash_cols - 1:
					continue
				if k == 2 and cx == 0:
					continue
				if k >= 2 and cy == hash_rows - 1:
					continue
				var b := hash_next[a] if k == 0 else hash_heads[h + hash_offsets[k]]
				var seen := 0
				while b >= 0 and seen < CELL_LIMIT:
					var offset := positions[a] - positions[b]
					var d2 := offset.length_squared()
					if d2 < diameter * diameter:
						var distance := sqrt(d2)
						var normal := offset / distance if distance > 0.001 else Vector2.RIGHT.rotated(float((a * 37 + b * 17) % 628) * 0.01)
						var correction := normal * (diameter - distance + 0.02) * 0.5
						var pa := positions[a] + correction
						var pb := positions[b] - correction
						var a_ok := navigation._safe(pa, ball_radius)
						var b_ok := navigation._safe(pb, ball_radius)
						if a_ok:
							positions[a] = pa
						if b_ok:
							positions[b] = pb
						if a_ok and not b_ok and navigation._safe(pa + correction, ball_radius):
							positions[a] = pa + correction
						elif b_ok and not a_ok and navigation._safe(pb - correction, ball_radius):
							positions[b] = pb - correction
					b = hash_next[b]
					seen += 1

func _upload_swarm(alpha: float) -> void:
	var start := Time.get_ticks_usec()
	for a in range(count):
		var p := previous[a].lerp(positions[a], alpha)
		var sprite_scale := ball_radius / 5.5 * (0.9 if health[a] < max_health[a] else 1.0) * (0.88 if variants[a] == 1 else (1.1 if variants[a] == 2 else 1.0))
		# The artwork faces up in its unrotated pose.
		var facing := -previous_facings[a].lerp(facings[a], alpha) * sprite_scale
		instance_buffer[a * 8] = facing.y
		instance_buffer[a * 8 + 1] = facing.x
		instance_buffer[a * 8 + 4] = -facing.x
		instance_buffer[a * 8 + 5] = facing.y
		instance_buffer[a * 8 + 3] = p.x
		instance_buffer[a * 8 + 7] = p.y
	multimesh.buffer = instance_buffer
	multimesh.visible_instance_count = count
	upload_ms = lerpf(upload_ms, float(Time.get_ticks_usec() - start) / 1000.0, 0.15)

func _process(_delta: float) -> void:
	if running and count > 0:
		_upload_swarm(Engine.get_physics_interpolation_fraction())
