extends MultiMeshInstance2D

## Lightweight corpse pile prototype. Corpses are analytic sprites in one MultiMesh,
## not individual RigidBody2D nodes, so deaths never add bodies to the physics server.
const CAPACITY := 320
const CORPSE_LIFETIME := 17.0
const FADE_TIME := 2.5
const CORPSE_RADIUS := 2.0
const CORPSE_CELL_SIZE := 22.0
const CORPSE_PILE_DIAMETER := 12.0
const MAX_CONTACTS_PER_CORPSE := 6

var navigation
var rng := RandomNumberGenerator.new()
var positions := PackedVector2Array()
var velocities := PackedVector2Array()
var angles := PackedFloat32Array()
var angular_velocities := PackedFloat32Array()
var lifetimes := PackedFloat32Array()
var scales := PackedFloat32Array()
var active := PackedByteArray()
var next_slot := 0
var active_count := 0
var buffer := PackedFloat32Array()

func _ready() -> void:
	rng.seed = 81273
	positions.resize(CAPACITY)
	velocities.resize(CAPACITY)
	angles.resize(CAPACITY)
	angular_velocities.resize(CAPACITY)
	lifetimes.resize(CAPACITY)
	scales.resize(CAPACITY)
	active.resize(CAPACITY)
	buffer.resize(CAPACITY * 12)
	var sprite: Texture2D = preload("res://dead_gobbo.png")
	var quad := QuadMesh.new()
	quad.size = Vector2(28.0, 20.0)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_2D
	batch.use_colors = true
	batch.use_custom_data = false
	batch.mesh = quad
	batch.instance_count = CAPACITY
	batch.visible_instance_count = 0
	batch.custom_aabb = AABB(Vector3(-20, -20, -5), Vector3(2400, 1400, 10))
	multimesh = batch
	texture = sprite
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	z_index = 0

func configure(nav: Node) -> void:
	navigation = nav

func clear_corpses() -> void:
	active.fill(0)
	lifetimes.fill(0.0)
	next_slot = 0
	active_count = 0
	if multimesh != null:
		multimesh.visible_instance_count = 0

func add_corpses(world_points: PackedVector2Array) -> void:
	if world_points.is_empty():
		return
	# A large massacre is downsampled to the visible corpse cap instead of
	# allocating physics objects or iterating thousands of visual instances.
	var amount := mini(world_points.size(), CAPACITY)
	var stride := maxf(1.0, float(world_points.size()) / float(amount))
	for k in range(amount):
		var point_index := mini(world_points.size() - 1, floori(float(k) * stride))
		var index := next_slot
		next_slot = (next_slot + 1) % CAPACITY
		if active[index] == 0:
			active_count += 1
		positions[index] = to_local(world_points[point_index])
		var direction := Vector2.RIGHT.rotated(rng.randf_range(0.0, TAU))
		velocities[index] = direction * rng.randf_range(18.0, 62.0)
		angles[index] = rng.randf_range(-PI, PI)
		angular_velocities[index] = rng.randf_range(-8.0, 8.0)
		lifetimes[index] = CORPSE_LIFETIME * rng.randf_range(0.78, 1.15)
		scales[index] = rng.randf_range(0.78, 1.12)
		active[index] = 1
	_upload()

func _physics_process(delta: float) -> void:
	if active_count <= 0:
		return
	var changed := false
	var drag := exp(-2.8 * delta)
	var spin_drag := exp(-2.6 * delta)
	for i in range(CAPACITY):
		if active[i] == 0:
			continue
		lifetimes[i] = maxf(0.0, lifetimes[i] - delta)
		if lifetimes[i] <= 0.0:
			active[i] = 0
			active_count = maxi(0, active_count - 1)
			changed = true
			continue
		var candidate: Vector2 = positions[i] + velocities[i] * delta
		if _corpse_position_safe(candidate):
			positions[i] = candidate
		else:
			velocities[i] *= -0.08
			angular_velocities[i] *= 0.5
		velocities[i] *= drag
		angles[i] = wrapf(angles[i] + angular_velocities[i] * delta, -PI, PI)
		angular_velocities[i] *= spin_drag
		changed = true
	# A small spatial hash lets the capped corpse sprites bump and settle into
	# visible piles without O(n^2) pair checks or individual RigidBody2D nodes.
	var buckets: Dictionary = {}
	for i in range(CAPACITY):
		if active[i] == 0:
			continue
		var bucket_cell := Vector2i(floori(positions[i].x / CORPSE_CELL_SIZE), floori(positions[i].y / CORPSE_CELL_SIZE))
		if not buckets.has(bucket_cell):
			buckets[bucket_cell] = []
		var indices: Array = buckets[bucket_cell]
		indices.append(i)
	for i in range(CAPACITY):
		if active[i] == 0:
			continue
		var query_cell := Vector2i(floori(positions[i].x / CORPSE_CELL_SIZE), floori(positions[i].y / CORPSE_CELL_SIZE))
		var contacts_resolved := 0
		for oy in range(-1, 2):
			for ox in range(-1, 2):
				var neighbours: Array = buckets.get(query_cell + Vector2i(ox, oy), [])
				for other_variant in neighbours:
					var other: int = int(other_variant)
					if other <= i or active[other] == 0:
						continue
					var offset: Vector2 = positions[other] - positions[i]
					var distance_sq: float = offset.length_squared()
					var min_distance: float = CORPSE_PILE_DIAMETER * (scales[i] + scales[other]) * 0.5
					if distance_sq >= min_distance * min_distance:
						continue
					var distance := sqrt(maxf(distance_sq, 0.0001))
					var normal := offset / distance if distance > 0.001 else Vector2.RIGHT.rotated(float((i * 17 + other * 31) % 360) * PI / 180.0)
					var push := normal * ((min_distance - distance) * 0.42)
					var first_position: Vector2 = positions[i] - push
					var second_position: Vector2 = positions[other] + push
					if _corpse_position_safe(first_position):
						positions[i] = first_position
					if _corpse_position_safe(second_position):
						positions[other] = second_position
					# Inelastic contact sheds energy so bodies settle instead of jittering.
					velocities[i] *= 0.78
					velocities[other] *= 0.78
					angular_velocities[i] *= 0.88
					angular_velocities[other] *= 0.88
					changed = true
					contacts_resolved += 1
					if contacts_resolved >= MAX_CONTACTS_PER_CORPSE:
						break
			if contacts_resolved >= MAX_CONTACTS_PER_CORPSE:
				break
	if changed:
		_upload()

func _corpse_position_safe(candidate: Vector2) -> bool:
	if navigation == null or not is_instance_valid(navigation):
		return true
	var world_candidate: Vector2 = to_global(candidate)
	var layout_candidate: Vector2 = navigation.layout.to_local(world_candidate)
	return navigation.geometry.safe(layout_candidate, CORPSE_RADIUS)

func active_corpse_count() -> int:
	return active_count

func _upload() -> void:
	var visible := 0
	for i in range(CAPACITY):
		if active[i] == 0:
			continue
		var pos := positions[i]
		var angle := angles[i]
		var scale := scales[i]
		var c := cos(angle) * scale
		var sn := sin(angle) * scale
		var alpha := 1.0
		if lifetimes[i] < FADE_TIME:
			alpha = clampf(lifetimes[i] / FADE_TIME, 0.0, 1.0)
		var base := visible * 12
		buffer[base] = c
		buffer[base + 1] = sn
		buffer[base + 3] = pos.x
		buffer[base + 4] = -sn
		buffer[base + 5] = c
		buffer[base + 7] = pos.y
		buffer[base + 8] = 0.88
		buffer[base + 9] = 0.87
		buffer[base + 10] = 0.78
		buffer[base + 11] = alpha
		visible += 1
	multimesh.visible_instance_count = visible
	if visible > 0:
		multimesh.buffer = buffer
