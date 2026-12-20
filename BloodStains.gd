extends MultiMeshInstance2D

const CAPACITY := 4000
var count := 0
var buffer := PackedFloat32Array()
var rng := RandomNumberGenerator.new()
var dirty := false

func _ready() -> void:
	rng.seed = 3107
	buffer.resize(CAPACITY * 8)
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	image.fill(Color.TRANSPARENT)
	for y in range(16):
		for x in range(16):
			var d := pow((float(x) - 7.5) / 4.8, 2) + pow((float(y) - 8.0) / 3.4, 2)
			if d < 1.0:
				image.set_pixel(x, y, Color("#782d27") if d < 0.55 else Color("#652822"))
	for p in [Vector2i(2, 4), Vector2i(3, 3), Vector2i(12, 5), Vector2i(14, 9), Vector2i(11, 12), Vector2i(5, 13), Vector2i(1, 9)]:
		image.set_pixel(p.x, p.y, Color("#702b25"))
	var quad := QuadMesh.new()
	quad.size = Vector2(20, 20)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_2D
	batch.mesh = quad
	batch.instance_count = CAPACITY
	var map_size: Vector2i = $"../NavigationField".map_size
	batch.custom_aabb = AABB(Vector3(0, 0, -10), Vector3(map_size.x, map_size.y, 20))
	batch.visible_instance_count = 0
	multimesh = batch
	texture = ImageTexture.create_from_image(image)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func clear_stains() -> void:
	count = 0
	dirty = false
	multimesh.visible_instance_count = 0

func add_stains(points: PackedVector2Array) -> void:
	for p in points:
		if count >= CAPACITY:
			break
		var angle := float(rng.randi_range(0, 3)) * PI / 2.0
		var scale_value := rng.randf_range(0.75, 1.4)
		var c := cos(angle) * scale_value
		var s := sin(angle) * scale_value
		var i := count * 8
		buffer[i] = c
		buffer[i + 1] = -s
		buffer[i + 3] = p.x
		buffer[i + 4] = s
		buffer[i + 5] = c
		buffer[i + 7] = p.y
		count += 1
		dirty = true

func add_gate(center: Vector2, amount: int) -> void:
	var points := PackedVector2Array()
	for i in range(amount):
		points.append(center + Vector2(rng.randf_range(-24, -12), rng.randf_range(-45, 45)))
	add_stains(points)

func _process(_delta: float) -> void:
	if dirty:
		dirty = false
		multimesh.buffer = buffer
		multimesh.visible_instance_count = count
