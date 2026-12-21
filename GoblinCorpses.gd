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
const CORPSE_SPRITE_WIDTH := 28.0
const CORPSE_TINT := Color(0.62, 0.60, 0.56)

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
var sim_ms := 0.0
var upload_ms := 0.0
var hash_cols := 0
var hash_rows := 0
var cell_heads := PackedInt32Array()
var cell_next := PackedInt32Array()
var cell_of := PackedInt32Array()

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
	quad.size = Vector2(CORPSE_SPRITE_WIDTH, CORPSE_SPRITE_WIDTH * float(sprite.get_height()) / float(sprite.get_width()))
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
	hash_cols = 0
	hash_rows = 0
	cell_heads.clear()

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

func _layout_xform() -> Transform2D:
	if navigation == null or not is_instance_valid(navigation):
		return Transform2D.IDENTITY
	var layout = navigation.layout
	if layout == null or not is_instance_valid(layout):
		return Transform2D.IDENTITY
	return layout.get_global_transform().affine_inverse() * get_global_transform()

func _ensure_hash_capacity() -> void:
	if hash_cols > 0 and hash_rows > 0:
		return
	var size := Vector2i(2400, 1400)
	if navigation != null and is_instance_valid(navigation) and navigation.map_size.x > 0:
		size = navigation.map_size
	hash_cols = maxi(1, ceili(float(size.x) / CORPSE_CELL_SIZE))
	hash_rows = maxi(1, ceili(float(size.y) / CORPSE_CELL_SIZE))
	cell_heads.resize(hash_cols * hash_rows)
	cell_next.resize(CAPACITY)
	cell_of.resize(CAPACITY)

func _physics_process(delta: float) -> void:
	if active_count <= 0:
		sim_ms = lerpf(sim_ms, 0.0, 0.15)
		return
	var start_usec := Time.get_ticks_usec()
	var xform := _layout_xform()
	var identity := xform.is_equal_approx(Transform2D.IDENTITY)
	var geometry = navigation.geometry if navigation != null and is_instance_valid(navigation) else null
	var drag := exp(-2.8 * delta)
	var spin_drag := exp(-2.6 * delta)
	for i in range(CAPACITY):
		if active[i] == 0:
			continue
		lifetimes[i] = maxf(0.0, lifetimes[i] - delta)
		if lifetimes[i] <= 0.0:
			active[i] = 0
			active_count = maxi(0, active_count - 1)
			continue
		var candidate: Vector2 = positions[i] + velocities[i] * delta
		if geometry == null or geometry.safe(candidate if identity else xform * candidate, CORPSE_RADIUS):
			positions[i] = candidate
		else:
			velocities[i] *= -0.08
			angular_velocities[i] *= 0.5
		velocities[i] *= drag
		angles[i] = wrapf(angles[i] + angular_velocities[i] * delta, -PI, PI)
		angular_velocities[i] *= spin_drag
	if active_count <= 0:
		multimesh.visible_instance_count = 0
		sim_ms = lerpf(sim_ms, float(Time.get_ticks_usec() - start_usec) / 1000.0, 0.15)
		return
	# A small spatial hash lets the capped corpse sprites bump and settle into
	# visible piles without O(n^2) pair checks or per-tick allocations.
	_ensure_hash_capacity()
	var cols := hash_cols
	var rows := hash_rows
	var heads := cell_heads
	var nexts := cell_next
	var cells := cell_of
	heads.fill(-1)
	var inv_cell := 1.0 / CORPSE_CELL_SIZE
	for i in range(CAPACITY):
		if active[i] == 0:
			continue
		var lp: Vector2 = positions[i] if identity else xform * positions[i]
		var cx := clampi(int(lp.x * inv_cell), 0, cols - 1)
		var cy := clampi(int(lp.y * inv_cell), 0, rows - 1)
		var h := cy * cols + cx
		cells[i] = h
		nexts[i] = heads[h]
		heads[h] = i
	for i in range(CAPACITY):
		if active[i] == 0:
			continue
		var cell := cells[i]
		var cx := cell % cols
		var cy := int(cell / cols)
		var contacts_resolved := 0
		# Same cell: only higher slots (each unordered pair resolves once).
		var other := heads[cell]
		while other >= 0 and contacts_resolved < MAX_CONTACTS_PER_CORPSE:
			var next_other := nexts[other]
			if other > i and active[other] != 0:
				var pi: Vector2 = positions[i]
				var po: Vector2 = positions[other]
				var offset: Vector2 = po - pi
				var distance_sq: float = offset.length_squared()
				var min_distance: float = CORPSE_PILE_DIAMETER * (scales[i] + scales[other]) * 0.5
				if distance_sq < min_distance * min_distance:
					var distance := sqrt(maxf(distance_sq, 0.0001))
					var normal := offset / distance if distance > 0.001 else Vector2.RIGHT.rotated(float((i * 17 + other * 31) % 360) * PI / 180.0)
					var push := normal * ((min_distance - distance) * 0.42)
					var first_position: Vector2 = pi - push
					var second_position: Vector2 = po + push
					if geometry == null or geometry.safe(first_position if identity else xform * first_position, CORPSE_RADIUS):
						positions[i] = first_position
					if geometry == null or geometry.safe(second_position if identity else xform * second_position, CORPSE_RADIUS):
						positions[other] = second_position
					# Inelastic contact sheds energy so bodies settle instead of jittering.
					velocities[i] *= 0.78
					velocities[other] *= 0.78
					angular_velocities[i] *= 0.88
					angular_velocities[other] *= 0.88
					contacts_resolved += 1
			other = next_other
		# Forward neighbour cells cover the other eight neighbours once.
		for oy in range(0, 2):
			var ny := cy + oy
			if ny < 0 or ny >= rows:
				continue
			var row := ny * cols
			for ox in range(-1, 2):
				if oy == 0 and ox <= 0:
					continue
				var nx := cx + ox
				if nx < 0 or nx >= cols:
					continue
				other = heads[row + nx]
				while other >= 0 and contacts_resolved < MAX_CONTACTS_PER_CORPSE:
					var next_other := nexts[other]
					if active[other] != 0:
						var pi: Vector2 = positions[i]
						var po: Vector2 = positions[other]
						var offset: Vector2 = po - pi
						var distance_sq: float = offset.length_squared()
						var min_distance: float = CORPSE_PILE_DIAMETER * (scales[i] + scales[other]) * 0.5
						if distance_sq < min_distance * min_distance:
							var distance := sqrt(maxf(distance_sq, 0.0001))
							var normal := offset / distance if distance > 0.001 else Vector2.RIGHT.rotated(float((i * 17 + other * 31) % 360) * PI / 180.0)
							var push := normal * ((min_distance - distance) * 0.42)
							var first_position: Vector2 = pi - push
							var second_position: Vector2 = po + push
							if geometry == null or geometry.safe(first_position if identity else xform * first_position, CORPSE_RADIUS):
								positions[i] = first_position
							if geometry == null or geometry.safe(second_position if identity else xform * second_position, CORPSE_RADIUS):
								positions[other] = second_position
							velocities[i] *= 0.78
							velocities[other] *= 0.78
							angular_velocities[i] *= 0.88
							angular_velocities[other] *= 0.88
							contacts_resolved += 1
					other = next_other
	_upload()
	sim_ms = lerpf(sim_ms, float(Time.get_ticks_usec() - start_usec) / 1000.0, 0.15)

func _corpse_position_safe(candidate: Vector2) -> bool:
	if navigation == null or not is_instance_valid(navigation):
		return true
	return navigation.geometry.safe(_layout_xform() * candidate, CORPSE_RADIUS)

func active_corpse_count() -> int:
	return active_count

func _upload() -> void:
	var start_usec := Time.get_ticks_usec()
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
		buffer[base + 8] = CORPSE_TINT.r
		buffer[base + 9] = CORPSE_TINT.g
		buffer[base + 10] = CORPSE_TINT.b
		buffer[base + 11] = alpha
		visible += 1
	multimesh.visible_instance_count = visible
	if visible > 0:
		multimesh.buffer = buffer
	upload_ms = lerpf(upload_ms, float(Time.get_ticks_usec() - start_usec) / 1000.0, 0.15)
