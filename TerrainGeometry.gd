@tool
extends RefCounted

const MASK_CELL := 2.0
const BUCKET := 24.0
const MARGIN := 8.0
const EDGE_BUCKET := 48.0

var world_size := Vector2i.ZERO
var mask_size := Vector2i.ZERO
var mask := PackedByteArray()
var buckets: Dictionary = {}

func build(roads: Array, walls: Array, dimensions: Vector2i, boundaries: bool = true) -> void:
	world_size = dimensions
	mask_size = Vector2i(ceili(dimensions.x / MASK_CELL), ceili(dimensions.y / MASK_CELL))
	mask.resize(mask_size.x * mask_size.y)
	mask.fill(0)
	buckets.clear()
	var shapes: Array = []
	for road in roads:
		var pts := _simplify(road.points)
		shapes.append(pts)
		_raster(pts, road.cost)
	var wall_shapes: Array = []
	for wall in walls:
		var pts := _simplify(wall.points)
		wall_shapes.append(pts)
		_raster(pts, 0)
	if not boundaries:
		return
	# Index nearby edges before splitting intersections. Large maps only compare
	# edges that occupy the same spatial buckets.
	var segments: Array = []
	var index: Dictionary = {}
	for pts in shapes + wall_shapes:
		for i in range(pts.size()):
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[(i + 1) % pts.size()]
			if a.distance_squared_to(b) < 0.0001:
				continue
			var id := segments.size()
			segments.append([a, b])
			var lo := a.min(b) / EDGE_BUCKET
			var hi := a.max(b) / EDGE_BUCKET
			for y in range(floori(lo.y), floori(hi.y) + 1):
				for x in range(floori(lo.x), floori(hi.x) + 1):
					var key := Vector2i(x, y)
					if not index.has(key):
						index[key] = []
					index[key].append(id)
	for i in range(segments.size()):
		var a: Vector2 = segments[i][0]
		var b: Vector2 = segments[i][1]
		var d := b - a
		var lo := a.min(b) / EDGE_BUCKET
		var hi := a.max(b) / EDGE_BUCKET
		var candidates: Dictionary = {}
		for y in range(floori(lo.y), floori(hi.y) + 1):
			for x in range(floori(lo.x), floori(hi.x) + 1):
				for id in index.get(Vector2i(x, y), []):
					candidates[id] = true
		var cuts: Array[float] = [0.0, 1.0]
		for id in candidates:
			if id == i:
				continue
			var hit = Geometry2D.segment_intersects_segment(a, b, segments[id][0], segments[id][1])
			if hit != null:
				cuts.append(clampf((Vector2(hit) - a).dot(d) / d.length_squared(), 0, 1))
		cuts.sort()
		var normal := d.orthogonal().normalized() * 0.3
		for k in range(cuts.size() - 1):
			if cuts[k + 1] - cuts[k] < 0.00001:
				continue
			var start := a + d * cuts[k]
			var end := a + d * cuts[k + 1]
			var mid := (start + end) * 0.5
			if _inside(mid + normal, shapes, wall_shapes) != _inside(mid - normal, shapes, wall_shapes):
				_add_boundary(start, end)

func _simplify(points: PackedVector2Array) -> PackedVector2Array:
	if points.size() < 5:
		return points
	# Split the closed contour in two for Douglas-Peucker simplification.
	var far := 1
	for i in range(2, points.size()):
		if points[0].distance_squared_to(points[i]) > points[0].distance_squared_to(points[far]):
			far = i
	var a := points.slice(0, far + 1)
	var b := points.slice(far)
	b.append(points[0])
	var result := _simplify_open(a)
	var tail := _simplify_open(b)
	for i in range(1, tail.size() - 1):
		result.append(tail[i])
	return result if result.size() >= 3 else points

func _simplify_open(points: PackedVector2Array) -> PackedVector2Array:
	if points.size() <= 2:
		return points
	var a := points[0]
	var b := points[points.size() - 1]
	var d := b - a
	var best := 0.25
	var split := -1
	for i in range(1, points.size() - 1):
		var t := clampf((points[i] - a).dot(d) / maxf(d.length_squared(), 0.00001), 0, 1)
		var dist := points[i].distance_squared_to(a + d * t)
		if dist > best:
			best = dist
			split = i
	if split < 0:
		return PackedVector2Array([a, b])
	var left := _simplify_open(points.slice(0, split + 1))
	var right := _simplify_open(points.slice(split))
	left.resize(left.size() - 1)
	left.append_array(right)
	return left

func _inside(p: Vector2, roads: Array, walls: Array) -> bool:
	var on_road := false
	for road in roads:
		if Geometry2D.is_point_in_polygon(p, road):
			on_road = true
			break
	if not on_road:
		return false
	for wall in walls:
		if Geometry2D.is_point_in_polygon(p, wall):
			return false
	return true

func _raster(points: PackedVector2Array, value: int) -> void:
	var rows: Array = []
	rows.resize(mask_size.y)
	for i in range(points.size()):
		var a := points[i]
		var b := points[(i + 1) % points.size()]
		if absf(a.y - b.y) < 0.0001:
			continue
		var first := maxi(0, ceili(minf(a.y, b.y) / MASK_CELL - 0.5))
		var last := mini(mask_size.y - 1, ceili(maxf(a.y, b.y) / MASK_CELL - 0.5) - 1)
		for y in range(first, last + 1):
			if rows[y] == null:
				rows[y] = []
			var scan := (float(y) + 0.5) * MASK_CELL
			rows[y].append(a.x + (scan - a.y) * (b.x - a.x) / (b.y - a.y))
	for y in range(mask_size.y):
		if rows[y] == null:
			continue
		var xs: Array = rows[y]
		xs.sort()
		for k in range(0, xs.size() - 1, 2):
			var left := clampi(ceili(xs[k] / MASK_CELL - 0.5), 0, mask_size.x)
			var right := clampi(ceili(xs[k + 1] / MASK_CELL - 0.5), 0, mask_size.x)
			for x in range(left, right):
				var idx := y * mask_size.x + x
				if value == 0 or mask[idx] == 0 or value < mask[idx]:
					mask[idx] = value

func _add_boundary(a: Vector2, b: Vector2) -> void:
	var low := (a.min(b) - Vector2.ONE * MARGIN) / BUCKET
	var high := (a.max(b) + Vector2.ONE * MARGIN) / BUCKET
	for y in range(floori(low.y), floori(high.y) + 1):
		for x in range(floori(low.x), floori(high.x) + 1):
			var key := Vector2i(x, y)
			if not buckets.has(key):
				buckets[key] = []
			buckets[key].append([a, b])

func cost_at(p: Vector2) -> int:
	var x := floori(p.x / MASK_CELL)
	var y := floori(p.y / MASK_CELL)
	if x < 0 or y < 0 or x >= mask_size.x or y >= mask_size.y:
		return 0
	return mask[y * mask_size.x + x]

func contains(p: Vector2) -> bool:
	return cost_at(p) != 0

func safe(p: Vector2, radius: float) -> bool:
	if not contains(p):
		return false
	var key := Vector2i(floori(p.x / BUCKET), floori(p.y / BUCKET))
	for segment in buckets.get(key, []):
		var a: Vector2 = segment[0]
		var d: Vector2 = segment[1] - a
		var t := clampf((p - a).dot(d) / maxf(d.length_squared(), 0.00001), 0, 1)
		if p.distance_squared_to(a + d * t) < radius * radius:
			return false
	return true
