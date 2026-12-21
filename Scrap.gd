extends MultiMeshInstance2D

const SwarmType = preload("res://SwarmGPU.gd")
const CAPACITY := 4000
const VISUAL_CAP := 400
const HASH_SIZE := 48.0
const MAGNET_RADIUS := 38.0
const PICKUP_RADIUS := 8.0
const CELL_SAMPLE_LIMIT := 6

signal collected(amount: int)
@onready var swarm: SwarmType = $"../Swarm"

var hash_cols := 0
var hash_rows := 0
var positions := PackedVector2Array()
var velocities := PackedVector2Array()
var heads := PackedInt32Array()
var links := PackedInt32Array()
var buffer := PackedFloat32Array()
var rng := RandomNumberGenerator.new()
var count := 0
var overflow := 0
var running := false

func _ready() -> void:
	rng.seed = 991
	positions.resize(CAPACITY)
	velocities.resize(CAPACITY)
	hash_cols = ceili(swarm.navigation.map_size.x / HASH_SIZE)
	hash_rows = ceili(swarm.navigation.map_size.y / HASH_SIZE)
	heads.resize(hash_cols * hash_rows)
	links.resize(SwarmType.MAX_GOBLINS)
	buffer.resize(CAPACITY * 8)
	for i in range(CAPACITY):
		buffer[i * 8] = 1.0
		buffer[i * 8 + 5] = 1.0
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	image.fill(Color.TRANSPARENT)
	for y in range(16):
		for x in range(16):
			var d := absf(float(x) - 7.5) + absf(float(y) - 7.5)
			if d < 7:
				image.set_pixel(x, y, Color("#8b5926") if d > 5 else Color("#e6b94d"))
			if absf(float(x) - 6) + absf(float(y) - 5) < 2:
				image.set_pixel(x, y, Color("#fff1a3"))
	var quad := QuadMesh.new()
	quad.size = Vector2(9, 9)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_2D
	batch.mesh = quad
	batch.instance_count = CAPACITY
	var map_size: Vector2i = swarm.navigation.map_size
	batch.custom_aabb = AABB(Vector3(0, 0, -10), Vector3(map_size.x, map_size.y, 20))
	batch.visible_instance_count = 0
	multimesh = batch
	texture = ImageTexture.create_from_image(image)

func start_raid() -> void:
	clear_drops()
	running = true

func clear_drops() -> void:
	running = false
	count = 0
	overflow = 0
	multimesh.visible_instance_count = 0

func drop_positions(points: PackedVector2Array) -> void:
	for p in points:
		_add_drop(p)

func drop_gate(amount: int) -> void:
	for i in range(amount):
		_add_drop(swarm.navigation.gate_position + Vector2(rng.randf_range(-23, -12), rng.randf_range(-swarm.navigation.gate_half_width + 5, swarm.navigation.gate_half_width - 5)))

func drop_burst(center: Vector2, amount: int) -> void:
	for i in range(amount):
		_add_drop(center + Vector2(rng.randf_range(-12, 12), rng.randf_range(-12, 12)))

func _add_drop(p: Vector2) -> void:
	if count >= VISUAL_CAP or count >= CAPACITY:
		overflow += 1
		return
	positions[count] = p
	velocities[count] = Vector2.RIGHT.rotated(rng.randf_range(0, TAU)) * rng.randf_range(35, 90)
	count += 1

func collect_all() -> int:
	var amount := count + overflow
	clear_drops()
	return amount

func _remove_at(i: int) -> void:
	count -= 1
	positions[i] = positions[count]
	velocities[i] = velocities[count]

func _physics_process(delta: float) -> void:
	if not running:
		return
	var picked := overflow
	overflow = 0
	if count > 0:
		var mag_sq := MAGNET_RADIUS * MAGNET_RADIUS
		var pick_sq := PICKUP_RADIUS * PICKUP_RADIUS
		if swarm.count > 0:
			heads.fill(-1)
			var hc := hash_cols
			var hr := hash_rows
			var inv := 1.0 / HASH_SIZE
			for a in range(swarm.count):
				var sp := swarm.positions[a]
				var h := clampi(int(sp.y * inv), 0, hr - 1) * hc + clampi(int(sp.x * inv), 0, hc - 1)
				links[a] = heads[h]
				heads[h] = a
		var i := 0
		var inv_h := 1.0 / HASH_SIZE
		while i < count:
			var p := positions[i]
			var nearest := Vector2.ZERO
			var best := mag_sq
			var found := false
			if swarm.count > 0:
				var hx := clampi(int(p.x * inv_h), 0, hash_cols - 1)
				var hy := clampi(int(p.y * inv_h), 0, hash_rows - 1)
				# Check center cell first with a tight per-cell cap.
				var center_a := heads[hy * hash_cols + hx]
				var seen := 0
				while center_a >= 0 and seen < CELL_SAMPLE_LIMIT:
					var q := swarm.positions[center_a]
					var d := p.distance_squared_to(q)
					if d < best:
						best = d
						nearest = q
						found = true
						if best <= pick_sq:
							break
					center_a = links[center_a]
					seen += 1
				if not found:
					for y in range(maxi(0, hy - 1), mini(hash_rows, hy + 2)):
						for x in range(maxi(0, hx - 1), mini(hash_cols, hx + 2)):
							if x == hx and y == hy:
								continue
							var a := heads[y * hash_cols + x]
							var s := 0
							while a >= 0 and s < CELL_SAMPLE_LIMIT:
								var q := swarm.positions[a]
								var d := p.distance_squared_to(q)
								if d < best:
									best = d
									nearest = q
									found = true
									if best <= pick_sq:
										break
								a = links[a]
								s += 1
							if best <= pick_sq:
								break
						if best <= pick_sq:
							break
			if found:
				if best <= pick_sq:
					picked += 1
					_remove_at(i)
					continue
				positions[i] = p.move_toward(nearest, 320.0 * delta)
				velocities[i] = Vector2.ZERO
			else:
				positions[i] = p + velocities[i] * delta
				velocities[i] = velocities[i].move_toward(Vector2.ZERO, 180.0 * delta)
			i += 1
		_upload()
	if picked > 0:
		collected.emit(picked)

func _upload() -> void:
	for i in range(count):
		buffer[i * 8 + 3] = positions[i].x
		buffer[i * 8 + 7] = positions[i].y
	multimesh.buffer = buffer
	multimesh.visible_instance_count = count
