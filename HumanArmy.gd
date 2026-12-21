extends MultiMeshInstance2D

signal fallen(points: PackedVector2Array)

const Flow = preload("res://FlowField.gd")
const Humans = preload("res://HumanUnits.gd")

const MAX_TROOPS := 160
const HASH_SIZE := 32.0
const DEFAULT_GATE_LEVIES := 4
const DEFAULT_GATE_MEN_AT_ARMS := 2
const MEN_AT_ARMS_PER_BARRACK := 2
const SEPARATION_STRENGTH := 0.75
const TARGET_RESCAN_MIN := 0.22
const TARGET_RESCAN_MAX := 0.34
const FLOW_BLOCKER_PADDING := 9.0
const BLOCKER_FLOW_CHECK_INTERVAL := 0.85

var navigation
var swarm
var defenses
var running := false
var count := 0
var spawned_total := 0
var fallen_total := 0
var next_uid := 1
var uid_to_index: Dictionary = {}
var uids := PackedInt32Array()

var positions := PackedVector2Array()
var previous := PackedVector2Array()
var facings := PackedVector2Array()
var health := PackedFloat32Array()
var max_health := PackedFloat32Array()
var unit_types := PackedInt32Array()
var attack_timers := PackedFloat32Array()
var target_uids := PackedInt32Array()
var target_scan_timers := PackedFloat32Array()
var speeds := PackedFloat32Array()
var damages := PackedFloat32Array()
var attack_intervals := PackedFloat32Array()
var attack_ranges := PackedFloat32Array()
var aggro_ranges := PackedFloat32Array()
var collision_radii := PackedFloat32Array()
var visual_scales := PackedFloat32Array()
var tints := PackedColorArray()
var alive := PackedByteArray()

var hash_cols := 1
var hash_rows := 1
var hash_heads := PackedInt32Array()
var hash_next := PackedInt32Array()
var cell_of := PackedInt32Array()
var instance_buffer := PackedFloat32Array()

var reverse_dirs := PackedVector2Array()
var reverse_walk := PackedByteArray()
var reverse_cols := 0
var reverse_rows := 0
var blocker_flow_timer := 0.0
var blocker_snapshot_ids := PackedInt32Array()
var last_sim_ms := 0.0

func _ready() -> void:
	# Draw below the Swarm (z 0) so goblins are never hidden behind a levy or
	# man-at-arms. DefensesGPU is drawn at the same negative z, so towers stay
	# behind the horde too.
	z_index = 0
	var texture_path := "res://men-at-arms.png" if ResourceLoader.exists("res://men-at-arms.png") else "res://knight.png"
	var texture := load(texture_path) as Texture2D
	if texture == null:
		texture = load("res://knight.png") as Texture2D
	var quad := QuadMesh.new()
	# Keep the sprite's authored aspect ratio; the old fixed 18x22 quad
	# squashed the wider men-at-arms sheet and made troops read far too small.
	var sprite_height := 28.0
	var sprite_width := sprite_height * float(texture.get_width()) / float(maxi(1, texture.get_height()))
	quad.size = Vector2(sprite_width, sprite_height)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_2D
	batch.use_colors = true
	batch.mesh = quad
	batch.instance_count = MAX_TROOPS
	batch.custom_aabb = AABB(Vector3(0, 0, -5), Vector3(2400, 1400, 10))
	batch.visible_instance_count = 0
	multimesh = batch
	self.texture = texture
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for array in [positions, previous, facings]:
		array.resize(MAX_TROOPS)
	for array in [health, max_health, attack_timers, target_scan_timers, speeds, damages, attack_intervals, attack_ranges, aggro_ranges, collision_radii, visual_scales]:
		array.resize(MAX_TROOPS)
	for array in [unit_types, alive, hash_next, cell_of, uids, target_uids]:
		array.resize(MAX_TROOPS)
	tints.resize(MAX_TROOPS)
	instance_buffer.resize(MAX_TROOPS * 12)
	hash_cols = 80
	hash_rows = 40
	hash_heads.resize(hash_cols * hash_rows)
	hash_heads.fill(-1)

func configure(nav, target_swarm, defense_root) -> void:
	navigation = nav
	swarm = target_swarm
	defenses = defense_root
	hash_cols = maxi(1, ceili(float(navigation.map_size.x) / HASH_SIZE))
	hash_rows = maxi(1, ceili(float(navigation.map_size.y) / HASH_SIZE))
	hash_heads.resize(hash_cols * hash_rows)
	hash_heads.fill(-1)

func clear_army() -> void:
	running = false
	count = 0
	spawned_total = 0
	fallen_total = 0
	next_uid = 1
	uid_to_index.clear()
	hash_heads.fill(-1)
	blocker_flow_timer = 0.0
	blocker_snapshot_ids.clear()
	if multimesh != null:
		multimesh.visible_instance_count = 0

func start_raid(gate_position: Vector2, barrack_spawn_points: Array = []) -> void:
	clear_army()
	if navigation == null or swarm == null:
		return
	_build_reverse_flow()
	running = true
	# The initial garrison sortie is a fixed foundation for Slice 3.2. Every map
	# gets Gate Levies and Men-at-Arms; Knight Towers can contribute extra
	# Men-at-Arms from their rally points. The Kingdom Director supplements this
	# starter force with Favor-funded reinforcement batches during the raid.
	for i in range(DEFAULT_GATE_LEVIES):
		var offset := Vector2(-34.0, (float(i) - 1.5) * 13.0)
		_spawn_from(Humans.LEVY, gate_position + offset, i)
	for i in range(DEFAULT_GATE_MEN_AT_ARMS):
		var offset := Vector2(-56.0, (float(i) - 0.5) * 16.0)
		_spawn_from(Humans.MEN_AT_ARMS, gate_position + offset, i)
	var ordinal := 0
	for point in barrack_spawn_points:
		var exit_direction := _reverse_flow_at(point)
		var spawn_origin: Vector2 = point - exit_direction * 26.0 if exit_direction.length_squared() > 0.01 else point + Vector2(26.0, 0.0)
		for slot in range(MEN_AT_ARMS_PER_BARRACK):
			var offset := Vector2(-10.0 - float(slot) * 10.0, (float(slot) - 0.5) * 15.0)
			_spawn_from(Humans.MEN_AT_ARMS, spawn_origin + offset, ordinal)
			ordinal += 1
	_rebuild_hash()
	_upload_instances(1.0)

func active_count() -> int:
	var total := 0
	for i in range(count):
		if alive[i] != 0:
			total += 1
	return total

func count_unit_type(unit_type: int) -> int:
	var total := 0
	for i in range(count):
		if alive[i] != 0 and unit_types[i] == unit_type:
			total += 1
	return total

## Dispatch a complete reinforcement batch from just inside the Gate. If every
## member cannot find a valid spawn point, roll back the partial batch so the
## Kingdom never pays for troops that did not appear.
func dispatch_troops(unit_type: int, amount: int, gate_position: Vector2) -> int:
	if not running or amount <= 0 or count + amount > MAX_TROOPS:
		return 0
	var start_count := count
	var start_spawned := spawned_total
	var center := gate_position - Vector2(52.0, 0.0)
	for slot in range(amount):
		var offset := Vector2(0.0, (float(slot) - float(amount - 1) * 0.5) * 15.0)
		var ordinal := start_spawned + slot + 17
		if _spawn_from(unit_type, center + offset, ordinal) < 0:
			for rollback_index in range(start_count, count):
				uid_to_index.erase(uids[rollback_index])
				alive[rollback_index] = 0
			count = start_count
			spawned_total = start_spawned
			_rebuild_hash()
			_upload_instances(1.0)
			return 0
	_rebuild_hash()
	_upload_instances(1.0)
	return amount

func rollback_last_dispatch(amount: int) -> void:
	var remove_count := mini(maxi(0, amount), count)
	if remove_count <= 0:
		return
	for index in range(count - 1, count - remove_count - 1, -1):
		uid_to_index.erase(uids[index])
		alive[index] = 0
	count -= remove_count
	spawned_total = maxi(0, spawned_total - remove_count)
	_rebuild_hash()
	_upload_instances(1.0)

func stop_raid() -> void:
	running = false
	if multimesh != null:
		multimesh.visible_instance_count = 0

func _build_reverse_flow() -> void:
	if navigation == null:
		return
	var obstacle_data: Array = []
	for blocker in navigation.blocker_items:
		var blocker_world: Vector2 = blocker.get("pos", Vector2.INF)
		if blocker_world == Vector2.INF:
			continue
		var blocker_local: Vector2 = navigation.layout.to_local(blocker_world)
		obstacle_data.append({"pos": blocker_local, "radius": float(blocker.get("radius", 0.0))})
	var source: Dictionary = Flow.build(
		navigation.layout, navigation.blocked, navigation.geometry,
		navigation.spawn_position, true, Vector2.INF, PackedInt32Array(),
		obstacle_data, FLOW_BLOCKER_PADDING, Humans.MAX_COLLISION_RADIUS
	)
	var size: Vector2i = source["size"]
	reverse_dirs = source["dirs"]
	reverse_walk = source["walk"]
	reverse_cols = size.x
	reverse_rows = size.y
	# If defenders happen to seal a narrow road completely, retain a usable
	# base route. Local steering still respects their live collision circles.
	var gate_test := _sample_reverse_grid(navigation.gate_position - Vector2(52.0, 0.0))
	if gate_test.length_squared() < 0.01:
		source = Flow.build(
			navigation.layout, navigation.blocked, navigation.geometry,
			navigation.spawn_position, true, Vector2.INF, PackedInt32Array(),
			[], 0.0, Humans.MAX_COLLISION_RADIUS
		)
		size = source["size"]
		reverse_dirs = source["dirs"]
		reverse_walk = source["walk"]
		reverse_cols = size.x
		reverse_rows = size.y
	_capture_blocker_snapshot()

func rebuild_flow_field() -> void:
	if navigation != null:
		_build_reverse_flow()

func _capture_blocker_snapshot() -> void:
	blocker_snapshot_ids.clear()
	for blocker in navigation.blocker_items:
		blocker_snapshot_ids.append(int(blocker.get("id", -1)))

func _blockers_changed_enough() -> bool:
	if blocker_snapshot_ids.size() != navigation.blocker_items.size():
		return true
	for i in range(navigation.blocker_items.size()):
		var blocker: Dictionary = navigation.blocker_items[i]
		if int(blocker.get("id", -1)) != blocker_snapshot_ids[i]:
			return true
	return false

func _spawn_from(unit_type: int, origin: Vector2, ordinal: int) -> int:
	if count >= MAX_TROOPS:
		return -1
	var definition := Humans.get_definition(unit_type)
	if definition.is_empty():
		return -1
	var radius := float(definition["collision_radius"])
	var point := _find_spawn_point(origin, radius, ordinal)
	if point == Vector2.INF:
		return -1
	var uid := next_uid
	next_uid += 1
	var i := count
	positions[i] = point
	previous[i] = point
	var flow := _reverse_flow_at(point)
	var initial_heading: Vector2 = flow
	if initial_heading.length_squared() <= 0.01:
		var spawn_world: Vector2 = navigation.layout.to_global(navigation.spawn_position)
		initial_heading = spawn_world - point
	if initial_heading.length_squared() <= 0.01:
		initial_heading = Vector2.LEFT
	facings[i] = initial_heading.normalized()
	unit_types[i] = unit_type
	max_health[i] = float(definition["max_health"])
	health[i] = max_health[i]
	speeds[i] = float(definition["move_speed"])
	damages[i] = float(definition["damage"])
	attack_intervals[i] = float(definition["attack_interval"])
	attack_ranges[i] = float(definition["attack_range"])
	aggro_ranges[i] = float(definition["aggro_range"])
	collision_radii[i] = radius
	visual_scales[i] = float(definition["visual_scale"])
	tints[i] = definition["tint"]
	attack_timers[i] = randf_range(0.15, 0.65)
	target_uids[i] = -1
	target_scan_timers[i] = fmod(float(ordinal) * 0.137, TARGET_RESCAN_MAX)
	alive[i] = 1
	uids[i] = uid
	uid_to_index[uid] = i
	count += 1
	spawned_total += 1
	return uid

func _human_safe(point: Vector2, radius: float) -> bool:
	# Respect the same dynamic blocker set as the rest of the battlefield so
	# fresh troops do not spawn inside existing Knight/ Warden defenders.
	return navigation.safe_fast(point, radius)

func _find_spawn_point(origin: Vector2, radius: float, ordinal: int) -> Vector2:
	for ring in range(8):
		var distance := float(ring) * 10.0
		var slots := 1 if ring == 0 else maxi(8, int(TAU * distance / 12.0))
		var start := (ordinal * 5) % slots
		for step in range(slots):
			var slot := (start + step) % slots
			var angle := TAU * float(slot) / float(slots)
			var candidate := origin + Vector2.RIGHT.rotated(angle) * distance
			if not _human_safe(candidate, radius):
				continue
			if _troop_spawn_clear(candidate, radius):
				return candidate
	var relocated: Vector2 = navigation.relocate(origin)
	return relocated if _human_safe(relocated, radius) and _troop_spawn_clear(relocated, radius) else Vector2.INF

func _troop_spawn_clear(point: Vector2, radius: float) -> bool:
	for i in range(count):
		if alive[i] != 0 and point.distance_squared_to(positions[i]) < pow(radius + collision_radii[i] + 3.0, 2):
			return false
	return true

func _sample_reverse_grid(layout_point: Vector2) -> Vector2:
	if reverse_dirs.is_empty():
		return Vector2.ZERO
	var direction: Vector2 = navigation._sample_grid(reverse_dirs, reverse_walk, reverse_cols, reverse_rows, layout_point)
	if direction.length_squared() > 0.01:
		return direction
	# Bilinear sampling can return zero when a unit is at the edge of a narrow
	# road or beside a blocked flow cell. Search nearby walkable cells before
	# falling back to a straight-line vector that may point into the corner.
	var cell_x := floori(layout_point.x / Flow.CELL)
	var cell_y := floori(layout_point.y / Flow.CELL)
	for ring in range(1, 6):
		var best_distance := INF
		var best_direction := Vector2.ZERO
		for y in range(cell_y - ring, cell_y + ring + 1):
			if y < 0 or y >= reverse_rows:
				continue
			for x in range(cell_x - ring, cell_x + ring + 1):
				if x < 0 or x >= reverse_cols or (abs(x - cell_x) != ring and abs(y - cell_y) != ring):
					continue
				var index := y * reverse_cols + x
				if reverse_walk[index] == 0 or reverse_dirs[index].length_squared() <= 0.01:
					continue
				var center := (Vector2(x, y) + Vector2.ONE * 0.5) * Flow.CELL
				var candidate_world: Vector2 = navigation.layout.to_global(center)
				var midpoint_world: Vector2 = navigation.layout.to_global(layout_point.lerp(center, 0.5))
				# Do not borrow a flow direction from the far side of a wall or live
				# defender just because that cell is geometrically nearby.
				if not _human_safe(candidate_world, Humans.MAX_COLLISION_RADIUS) or not _human_safe(midpoint_world, Humans.MAX_COLLISION_RADIUS):
					continue
				var distance_sq := layout_point.distance_squared_to(center)
				if distance_sq < best_distance:
					best_distance = distance_sq
					best_direction = reverse_dirs[index]
		if best_direction.length_squared() > 0.01:
			return best_direction
	return Vector2.ZERO

func _reverse_flow_at(point: Vector2) -> Vector2:
	if navigation == null:
		return Vector2.ZERO
	var layout_point: Vector2 = navigation.layout.to_local(point)
	var direction := _sample_reverse_grid(layout_point)
	if direction.length_squared() > 0.01:
		return direction
	var spawn_world: Vector2 = navigation.layout.to_global(navigation.spawn_position)
	var to_spawn: Vector2 = spawn_world - point
	if to_spawn.length_squared() > 0.01 and _pursuit_path_clear(point, spawn_world, Humans.MAX_COLLISION_RADIUS):
		return to_spawn.normalized()
	# Do not steer straight through a wall when the reverse field has no usable
	# sample. A zero heading lets local avoidance recover or wait for a rebuild.
	return Vector2.ZERO

func _pursuit_path_clear(from_point: Vector2, to_point: Vector2, radius: float) -> bool:
	var distance := from_point.distance_to(to_point)
	if distance <= radius + 2.0:
		return true
	var checks := clampi(ceili(distance / 16.0), 2, 10)
	for step in range(1, checks):
		var sample := from_point.lerp(to_point, float(step) / float(checks))
		if not _human_safe(sample, radius):
			return false
	return true

func _move_with_avoidance(point: Vector2, desired_direction: Vector2, radius: float, step_distance: float) -> Vector2:
	if desired_direction.length_squared() <= 0.0001 or step_distance <= 0.0:
		return point
	var preferred := desired_direction.normalized()
	var direct := point + preferred * step_distance
	if _human_safe(direct, radius) and _human_safe(point.lerp(direct, 0.5), radius):
		return direct
	var best_point := point
	var best_score := -INF
	var route_samples := [1.0, 0.72, 0.46]
	for step_scale in route_samples:
		var distance := step_distance * float(step_scale)
		for sample_index in range(24):
			var candidate_direction := Vector2.RIGHT.rotated(TAU * float(sample_index) / 24.0)
			var candidate := point + candidate_direction * distance
			if not _human_safe(candidate, radius) or not _human_safe(point.lerp(candidate, 0.5), radius):
				continue
			var route_direction := _reverse_flow_at(candidate)
			var route_alignment := route_direction.dot(candidate_direction) if route_direction.length_squared() > 0.01 else 0.0
			var desired_alignment := preferred.dot(candidate_direction)
			var score := route_alignment * 1.35 + desired_alignment * 0.55
			if score > best_score:
				best_score = score
				best_point = candidate
	if best_point != point:
		return best_point
	# Final fallback uses the shared navigation slide solver, which checks the
	# same walls and live defender blockers as Goblin movement.
	var slid: Vector2 = navigation.slide_step(point, preferred * step_distance, radius, preferred)
	return slid if slid != point and _human_safe(slid, radius) else point

func _physics_process(delta: float) -> void:
	if not running:
		return
	var start_usec := Time.get_ticks_usec()
	blocker_flow_timer = maxf(0.0, blocker_flow_timer - delta)
	if blocker_flow_timer <= 0.0:
		blocker_flow_timer = BLOCKER_FLOW_CHECK_INTERVAL
		if _blockers_changed_enough():
			_build_reverse_flow()
	var i := count - 1
	while i >= 0:
		if alive[i] == 0:
			_remove_at(i)
		i -= 1
	if count == 0:
		_rebuild_hash()
		multimesh.visible_instance_count = 0
		last_sim_ms = lerpf(last_sim_ms, float(Time.get_ticks_usec() - start_usec) / 1000.0, 0.15)
		return
	var spawn_world: Vector2 = navigation.layout.to_global(navigation.spawn_position)
	var gate_world: Vector2 = navigation.layout.to_global(navigation.gate_position)
	var spawn_swarm: Vector2 = swarm.to_local(spawn_world)
	var gate_swarm: Vector2 = swarm.to_local(gate_world)
	for unit_index in range(count):
		previous[unit_index] = positions[unit_index]
	for unit_index in range(count):
		attack_timers[unit_index] = maxf(0.0, attack_timers[unit_index] - delta)
		target_scan_timers[unit_index] = maxf(0.0, target_scan_timers[unit_index] - delta)
		var point := positions[unit_index]
		var swarm_point: Vector2 = swarm.to_local(point)
		if target_scan_timers[unit_index] <= 0.0:
			target_uids[unit_index] = swarm.best_gate_threat_uid(swarm_point, aggro_ranges[unit_index], spawn_swarm, gate_swarm)
			target_scan_timers[unit_index] = lerpf(TARGET_RESCAN_MIN, TARGET_RESCAN_MAX, float((uids[unit_index] * 37) % 100) / 100.0)
		var target_uid: int = target_uids[unit_index]
		var target_local: Vector2 = swarm.goblin_position(target_uid) if target_uid >= 0 else Vector2.INF
		var target_point: Vector2 = swarm.to_global(target_local) if target_local != Vector2.INF else Vector2.INF
		var route_direction := _reverse_flow_at(point)
		var desired_direction := route_direction
		var stop_for_combat := false
		var target_distance := INF
		if target_point != Vector2.INF:
			var to_target: Vector2 = target_point - point
			target_distance = to_target.length()
			var target_path_clear := _pursuit_path_clear(point, target_point, collision_radii[unit_index])
			if target_distance <= attack_ranges[unit_index] and target_path_clear:
				stop_for_combat = true
				desired_direction = Vector2.ZERO
				if attack_timers[unit_index] <= 0.0:
					swarm.damage_goblin(target_uid, damages[unit_index], false, true)
					attack_timers[unit_index] = attack_intervals[unit_index]
			elif target_distance > 0.01 and target_path_clear:
				desired_direction = to_target / target_distance
				stop_for_combat = true
		var separation := Vector2.ZERO
		for other in range(count):
			if other == unit_index or alive[other] == 0:
				continue
			var offset := point - previous[other]
			var minimum := collision_radii[unit_index] + collision_radii[other] + 2.0
			var distance_sq := offset.length_squared()
			if distance_sq > 0.001 and distance_sq < minimum * minimum:
				separation += offset.normalized() * ((minimum - sqrt(distance_sq)) / minimum)
		if separation.length_squared() > 0.01:
			if stop_for_combat and target_distance <= attack_ranges[unit_index]:
				desired_direction = separation.normalized() * 0.12
			else:
				desired_direction = (desired_direction + separation * SEPARATION_STRENGTH).normalized()
		var next := _move_with_avoidance(point, desired_direction, collision_radii[unit_index], speeds[unit_index] * delta)
		positions[unit_index] = next
		var motion := next - point
		if motion.length_squared() > 0.04:
			facings[unit_index] = motion.normalized()
		elif desired_direction.length_squared() > 0.01:
			# Keep Men-at-Arms facing their intended travel heading when crowding
			# or a tight corner temporarily prevents visible displacement.
			facings[unit_index] = desired_direction.normalized()

	# Cross-faction contact is resolved by Swarm in its own packed-array tick.
	_rebuild_hash()
	_upload_instances(Engine.get_physics_interpolation_fraction())
	last_sim_ms = lerpf(last_sim_ms, float(Time.get_ticks_usec() - start_usec) / 1000.0, 0.15)

func nearest_uid_in_radius(center: Vector2, radius: float) -> int:
	if count == 0:
		return -1
	var best_sq := radius * radius
	var best_uid := -1
	var x0 := clampi(floori((center.x - radius) / HASH_SIZE), 0, hash_cols - 1)
	var x1 := clampi(floori((center.x + radius) / HASH_SIZE), 0, hash_cols - 1)
	var y0 := clampi(floori((center.y - radius) / HASH_SIZE), 0, hash_rows - 1)
	var y1 := clampi(floori((center.y + radius) / HASH_SIZE), 0, hash_rows - 1)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var cursor := hash_heads[y * hash_cols + x]
			while cursor >= 0:
				if alive[cursor] != 0:
					var distance_sq := center.distance_squared_to(positions[cursor])
					if distance_sq <= best_sq:
						best_sq = distance_sq
						best_uid = uids[cursor]
				cursor = hash_next[cursor]
	return best_uid

func unit_position(uid: int) -> Vector2:
	var index := int(uid_to_index.get(uid, -1))
	return positions[index] if index >= 0 and index < count and alive[index] != 0 else Vector2.INF

func damage_uid(uid: int, amount: float) -> bool:
	var index := int(uid_to_index.get(uid, -1))
	if index < 0 or index >= count or alive[index] == 0 or amount <= 0.0:
		return false
	health[index] = maxf(0.0, health[index] - amount)
	if health[index] <= 0.0:
		var death_position := positions[index]
		alive[index] = 0
		fallen_total += 1
		fallen.emit(PackedVector2Array([death_position]))
	return true

func damage_area(center: Vector2, radius: float, amount: float) -> int:
	var hits := 0
	var radius_sq := radius * radius
	# Descending order makes compact-on-death removal safe for multi-target AoE.
	for i in range(count - 1, -1, -1):
		if alive[i] != 0 and positions[i].distance_squared_to(center) <= radius_sq:
			var uid := uids[i]
			if damage_uid(uid, amount):
				hits += 1
	return hits

func _remove_at(index: int) -> void:
	uid_to_index.erase(uids[index])
	var last := count - 1
	if index != last:
		for array in [positions, previous, facings]:
			array[index] = array[last]
		for array in [health, max_health, unit_types, attack_timers, target_uids, target_scan_timers, speeds, damages, attack_intervals, attack_ranges, aggro_ranges, collision_radii, visual_scales, tints, alive, uids]:
			array[index] = array[last]
		if alive[index] != 0:
			uid_to_index[uids[index]] = index
	count = last

func _rebuild_hash() -> void:
	hash_heads.fill(-1)
	for i in range(count):
		if alive[i] == 0:
			continue
		var x := clampi(floori(positions[i].x / HASH_SIZE), 0, hash_cols - 1)
		var y := clampi(floori(positions[i].y / HASH_SIZE), 0, hash_rows - 1)
		var cell := y * hash_cols + x
		cell_of[i] = cell
		hash_next[i] = hash_heads[cell]
		hash_heads[cell] = i

func _upload_instances(alpha: float) -> void:
	for i in range(count):
		if alive[i] == 0:
			continue
		var point := previous[i].lerp(positions[i], alpha)
		var facing := facings[i]
		var scale := visual_scales[i]
		var base := i * 12
		# Copy the Goblin renderer's exact TRANSFORM_2D basis. Both sprite sheets
		# use the same local forward axis, so their facing must be transformed in
		# precisely the same way. Keep translation at +3/+7 and basis at +0/+1/+4/+5.
		var fx_v := -facing.x * scale
		var fy_v := -facing.y * scale
		instance_buffer[base] = fy_v
		instance_buffer[base + 1] = fx_v
		instance_buffer[base + 2] = 0.0
		instance_buffer[base + 3] = point.x
		instance_buffer[base + 4] = -fx_v
		instance_buffer[base + 5] = fy_v
		instance_buffer[base + 6] = 0.0
		instance_buffer[base + 7] = point.y
		instance_buffer[base + 8] = tints[i].r
		instance_buffer[base + 9] = tints[i].g
		instance_buffer[base + 10] = tints[i].b
		instance_buffer[base + 11] = tints[i].a
	multimesh.buffer = instance_buffer
	multimesh.visible_instance_count = count

func _process(_delta: float) -> void:
	if running and count > 0:
		_upload_instances(Engine.get_physics_interpolation_fraction())
