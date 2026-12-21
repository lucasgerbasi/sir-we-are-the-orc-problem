@tool
extends RefCounted

const MASK_CELL := 2.0
const BUCKET := 24.0
const MARGIN := 20.0
const EDGE_BUCKET := 48.0
# safe_mask is deliberately conservative for the common 5.5-7px unit radius.
# Larger units must use the exact boundary-distance query.
const FAST_SAFE_RADIUS := 7.0
const SAFE_CLEARANCE := 9.0
const SIMPLIFY_TOLERANCE_SQ := 0.04

var world_size := Vector2i.ZERO
var mask_size := Vector2i.ZERO
var mask := PackedByteArray()
var safe_mask := PackedByteArray()
var buckets: Dictionary = {}
var boundary_segments: Array[PackedVector2Array] = []
var has_boundaries := false

func build(terrain_regions: Array, walls: Array, dimensions: Vector2i, boundaries: bool = true) -> void:
	world_size = dimensions
	mask_size = Vector2i(ceili(dimensions.x / MASK_CELL), ceili(dimensions.y / MASK_CELL))
	mask.resize(mask_size.x * mask_size.y)
	mask.fill(0)
	safe_mask.resize(mask_size.x * mask_size.y)
	safe_mask.fill(0)
	buckets.clear()
	boundary_segments.clear()
	has_boundaries = false
	var shapes: Array = []
	for region in terrain_regions:
		var pts := _simplify_contour(region.points)
		if pts.size() < 3:
			continue
		shapes.append(pts)
		_raster(pts, int(region.cost))
	var wall_shapes: Array = []
	for wall in walls:
		var pts := _simplify_contour(wall.points)
		if pts.size() < 3:
			continue
		wall_shapes.append(pts)
		_raster(pts, 0)
	for i in range(mask.size()):
		safe_mask[i] = 1 if mask[i] != 0 else 0
	if not boundaries:
		return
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
				var t := clampf((Vector2(hit) - a).dot(d) / maxf(d.length_squared(), 0.00001), 0.0, 1.0)
				if t > 0.0001 and t < 0.9999:
					cuts.append(t)
		cuts.sort()
		var unique_cuts: Array[float] = []
		for cut in cuts:
			if unique_cuts.is_empty() or absf(cut - unique_cuts[unique_cuts.size() - 1]) > 0.0001:
				unique_cuts.append(cut)
		for k in range(unique_cuts.size() - 1):
			if unique_cuts[k + 1] - unique_cuts[k] < 0.00001:
				continue
			var start := a + d * unique_cuts[k]
			var end := a + d * unique_cuts[k + 1]
			var boundary_direction := end - start
			if boundary_direction.length_squared() < 0.0025:
				continue
			# A small adaptive offset avoids classifying points directly on the
			# polygon edge without jumping across short intersection fragments.
			var normal_distance := clampf(boundary_direction.length() * 0.15, 0.08, 0.75)
			var normal := boundary_direction.orthogonal().normalized() * normal_distance
			var mid := (start + end) * 0.5
			if _inside(mid + normal, shapes, wall_shapes) != _inside(mid - normal, shapes, wall_shapes):
				_add_boundary(start, end)
				_carve_safe_mask(start, end, SAFE_CLEARANCE)
	has_boundaries = not boundary_segments.is_empty()

func _simplify_contour(points: PackedVector2Array) -> PackedVector2Array:
	var cleaned := PackedVector2Array()
	for point in points:
		if cleaned.is_empty() or cleaned[cleaned.size() - 1].distance_squared_to(point) > 0.0001:
			cleaned.append(point)
	if cleaned.size() > 1 and cleaned[0].distance_squared_to(cleaned[cleaned.size() - 1]) <= 0.0001:
		cleaned.resize(cleaned.size() - 1)
	if cleaned.size() < 5:
		return cleaned
	# Keep a very small RDP error bound to reduce redundant baked-curve edges
	# without replacing a rounded corner with a visibly or physically flat chord.
	var farthest := 1
	for i in range(2, cleaned.size()):
		if cleaned[0].distance_squared_to(cleaned[i]) > cleaned[0].distance_squared_to(cleaned[farthest]):
			farthest = i
	var first_half := _simplify_open(cleaned.slice(0, farthest + 1))
	var second_half_points := cleaned.slice(farthest)
	second_half_points.append(cleaned[0])
	var second_half := _simplify_open(second_half_points)
	for i in range(1, second_half.size() - 1):
		first_half.append(second_half[i])
	return first_half if first_half.size() >= 3 else cleaned

func _simplify_open(points: PackedVector2Array) -> PackedVector2Array:
	if points.size() <= 2:
		return points
	var start: Vector2 = points[0]
	var end: Vector2 = points[points.size() - 1]
	var direction := end - start
	var best_distance_sq := SIMPLIFY_TOLERANCE_SQ
	var split_index := -1
	for i in range(1, points.size() - 1):
		var t := clampf((points[i] - start).dot(direction) / maxf(direction.length_squared(), 0.00001), 0.0, 1.0)
		var distance_sq := points[i].distance_squared_to(start + direction * t)
		if distance_sq > best_distance_sq:
			best_distance_sq = distance_sq
			split_index = i
	if split_index < 0:
		return PackedVector2Array([start, end])
	var left := _simplify_open(points.slice(0, split_index + 1))
	var right := _simplify_open(points.slice(split_index))
	left.resize(left.size() - 1)
	left.append_array(right)
	return left

func _carve_safe_mask(a: Vector2, b: Vector2, radius: float) -> void:
	var r2 := radius * radius
	var d := b - a
	var d_len_sq := maxf(d.length_squared(), 0.00001)
	var lo := (a.min(b) - Vector2.ONE * (radius + MASK_CELL)) / MASK_CELL
	var hi := (a.max(b) + Vector2.ONE * (radius + MASK_CELL)) / MASK_CELL
	var x0 := clampi(floori(lo.x), 0, mask_size.x - 1)
	var x1 := clampi(ceili(hi.x), 0, mask_size.x - 1)
	var y0 := clampi(floori(lo.y), 0, mask_size.y - 1)
	var y1 := clampi(ceili(hi.y), 0, mask_size.y - 1)
	for y in range(y0, y1 + 1):
		var py := (float(y) + 0.5) * MASK_CELL
		for x in range(x0, x1 + 1):
			var idx := y * mask_size.x + x
			if safe_mask[idx] == 0:
				continue
			var p := Vector2((float(x) + 0.5) * MASK_CELL, py)
			var t := clampf((p - a).dot(d) / d_len_sq, 0.0, 1.0)
			if p.distance_squared_to(a + d * t) <= r2:
				safe_mask[idx] = 0

func _inside(p: Vector2, terrain_shapes: Array, walls: Array) -> bool:
	var on_terrain := false
	for terrain_shape in terrain_shapes:
		if Geometry2D.is_point_in_polygon(p, terrain_shape):
			on_terrain = true
			break
	if not on_terrain:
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
				if value == 0:
					mask[idx] = 0
				elif mask[idx] == 0:
					mask[idx] = value
				else:
					# Overlay terrain regions can raise movement cost (rough ground)
					# without changing walkability. Walls are rasterized afterwards and
					# still override every terrain value with zero.
					mask[idx] = maxi(mask[idx], value)

func _add_boundary(a: Vector2, b: Vector2) -> void:
	if a.distance_squared_to(b) < 0.0001:
		return
	var segment := PackedVector2Array([a, b])
	boundary_segments.append(segment)
	var low := (a.min(b) - Vector2.ONE * MARGIN) / BUCKET
	var high := (a.max(b) + Vector2.ONE * MARGIN) / BUCKET
	for y in range(floori(low.y), floori(high.y) + 1):
		for x in range(floori(low.x), floori(high.x) + 1):
			var key := Vector2i(x, y)
			if not buckets.has(key):
				buckets[key] = []
			buckets[key].append(segment)

func cost_at(p: Vector2) -> int:
	var x := floori(p.x / MASK_CELL)
	var y := floori(p.y / MASK_CELL)
	if x < 0 or y < 0 or x >= mask_size.x or y >= mask_size.y:
		return 0
	return mask[y * mask_size.x + x]

func contains(p: Vector2) -> bool:
	return cost_at(p) != 0

func safe(p: Vector2, radius: float) -> bool:
	var x := floori(p.x / MASK_CELL)
	var y := floori(p.y / MASK_CELL)
	if x < 0 or y < 0 or x >= mask_size.x or y >= mask_size.y:
		return false
	var idx := y * mask_size.x + x
	if mask[idx] == 0:
		return false
	# safe_mask is carved for a conservative 9px clearance; interior cells are
	# guaranteed clear for standard unit radii without the bucket segment scan.
	if has_boundaries and radius <= FAST_SAFE_RADIUS and safe_mask[idx] != 0:
		return true
	var bucket = buckets.get(Vector2i(floori(p.x / BUCKET), floori(p.y / BUCKET)))
	if bucket == null:
		return true
	var r2 := radius * radius
	for segment in bucket:
		var a: Vector2 = segment[0]
		var d: Vector2 = segment[1] - a
		var t := clampf((p - a).dot(d) / maxf(d.length_squared(), 0.00001), 0.0, 1.0)
		if p.distance_squared_to(a + d * t) <= r2:
			return false
	return true
