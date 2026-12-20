@tool
extends Polygon2D

## Terrain authored as walkable battlefield surface, rough ground, or blocking wall.
enum Kind { BATTLEFIELD, ROUGH_GROUND, WALL, ROAD }

@export_enum("Battlefield", "Rough Ground", "Wall", "Road") var kind: int = Kind.BATTLEFIELD:
	set(value):
		kind = value
		_update_region()

@export var surface_tint := Color("#789b59"):
	set(value):
		surface_tint = value
		if kind == Kind.BATTLEFIELD:
			color = surface_tint

## Lasso contours may be smoothed; point-by-point polygons keep exact corners.
@export var smooth_contour := true:
	set(value):
		smooth_contour = value
		_update_region()

@export var control_points := PackedVector2Array():
	set(value):
		control_points = value
		_update_region()

var shadow: Polygon2D
var wall_cap: Polygon2D

func _ready() -> void:
	_update_region()

func _update_region() -> void:
	# Always suppress outlines left behind by older painter versions, even
	# when the region has since been changed from Road to another kind.
	var previous_road_edge := get_node_or_null("RoadEdge") as Line2D
	if is_instance_valid(previous_road_edge):
		previous_road_edge.hide()

	# Terrain fills stay on the map's base canvas layer. Their visual order is
	# controlled by the Terrain -> Roads -> Walls sibling order, not by a higher
	# Z index that would put roads over towers, units, the Gate and HUD anchors.
	z_index = 0
	match kind:
		Kind.WALL:
			color = Color("#4d5358")
		Kind.ROUGH_GROUND:
			color = Color("#9f906e")
		Kind.ROAD:
			color = Color("#967d59")
		_:
			color = surface_tint

	if control_points.size() < 3:
		polygon = PackedVector2Array()
		_hide_generated_children()
		return

	var points := control_points.duplicate()
	if smooth_contour:
		var smoothed := _smooth_points(control_points)
		if _is_valid_polygon(smoothed):
			points = smoothed

	# Never hand a degenerate/self-intersecting polygon to Polygon2D. In
	# particular, do not call triangulate_polygon on an unfinished lasso.
	if not _is_valid_polygon(points):
		if _is_valid_polygon(control_points):
			points = control_points
		else:
			polygon = PackedVector2Array()
			_hide_generated_children()
			return

	polygon = points
	if not is_inside_tree():
		return

	match kind:
		Kind.WALL:
			_ensure_wall_children(points)
			if is_instance_valid(shadow):
				shadow.show()
			if is_instance_valid(wall_cap):
				wall_cap.show()
		Kind.ROAD:
			_hide_generated_children()
		Kind.ROUGH_GROUND:
			_hide_generated_children()
		_:
			_hide_generated_children()

	_notify_layout()

func _hide_generated_children() -> void:
	if is_instance_valid(shadow):
		shadow.hide()
	if is_instance_valid(wall_cap):
		wall_cap.hide()
	# Old projects may have an internally-generated RoadEdge from the previous
	# painter. Hide it so region fills have no automatic outline.
	var old_edge := get_node_or_null("RoadEdge") as Line2D
	if is_instance_valid(old_edge):
		old_edge.hide()

func _ensure_wall_children(points: PackedVector2Array) -> void:
	if not is_instance_valid(shadow):
		shadow = Polygon2D.new()
		shadow.name = "TerrainShadow"
		shadow.show_behind_parent = true
		shadow.position = Vector2(0, 3)
		shadow.color = Color(0.12, 0.15, 0.10, 0.32)
		add_child(shadow, false, Node.INTERNAL_MODE_BACK)
	shadow.polygon = points

	if not is_instance_valid(wall_cap):
		wall_cap = Polygon2D.new()
		wall_cap.name = "WallSurface"
		wall_cap.color = Color("#737b80")
		add_child(wall_cap, false, Node.INTERNAL_MODE_BACK)
	var center := Vector2.ZERO
	for point in points:
		center += point
	center /= float(points.size())
	var inset := PackedVector2Array()
	for point in points:
		inset.append(center + (point - center) * 0.83 + Vector2(0, -2))
	wall_cap.polygon = inset

func _smooth_points(source: PackedVector2Array) -> PackedVector2Array:
	if source.size() < 4:
		return source
	var curve := Curve2D.new()
	curve.bake_interval = 6.0
	var count := source.size()
	for i in range(count):
		var tangent := (source[(i + 1) % count] - source[(i + count - 1) % count]) / 6.0
		curve.add_point(source[i], -tangent, tangent)
	var closing_tangent := (source[1] - source[count - 1]) / 6.0
	curve.add_point(source[0], -closing_tangent, closing_tangent)
	var baked := curve.get_baked_points()
	if baked.size() > 1 and baked[0].distance_to(baked[baked.size() - 1]) < 0.1:
		baked.remove_at(baked.size() - 1)
	return _clean_points(baked)

func _clean_points(source: PackedVector2Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	for point in source:
		if not is_finite(point.x) or not is_finite(point.y):
			continue
		if result.is_empty() or result[result.size() - 1].distance_to(point) > 1.0:
			result.append(point)
	if result.size() > 1 and result[0].distance_to(result[result.size() - 1]) <= 2.0:
		result.remove_at(result.size() - 1)
	return result

func _polygon_area_twice(points: PackedVector2Array) -> float:
	var area := 0.0
	for i in range(points.size()):
		area += points[i].cross(points[(i + 1) % points.size()])
	return area

func _orientation(a: Vector2, b: Vector2, c: Vector2) -> float:
	return (b - a).cross(c - a)

func _point_on_segment(point: Vector2, a: Vector2, b: Vector2) -> bool:
	var ab := b - a
	var ap := point - a
	return absf(ab.cross(ap)) <= 0.01 and ap.dot(point - b) <= 0.01

func _segments_intersect(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> bool:
	var o1 := _orientation(a, b, c)
	var o2 := _orientation(a, b, d)
	var o3 := _orientation(c, d, a)
	var o4 := _orientation(c, d, b)
	if ((o1 > 0.01 and o2 < -0.01) or (o1 < -0.01 and o2 > 0.01)) and ((o3 > 0.01 and o4 < -0.01) or (o3 < -0.01 and o4 > 0.01)):
		return true
	if absf(o1) <= 0.01 and _point_on_segment(c, a, b):
		return true
	if absf(o2) <= 0.01 and _point_on_segment(d, a, b):
		return true
	if absf(o3) <= 0.01 and _point_on_segment(a, c, d):
		return true
	if absf(o4) <= 0.01 and _point_on_segment(b, c, d):
		return true
	return false

func _is_valid_polygon(points: PackedVector2Array) -> bool:
	var count := points.size()
	if count < 3:
		return false
	for point in points:
		if not is_finite(point.x) or not is_finite(point.y):
			return false
	if absf(_polygon_area_twice(points)) < 32.0:
		return false
	for i in range(count):
		var next_i := (i + 1) % count
		if points[i].distance_squared_to(points[next_i]) < 1.0:
			return false
		for j in range(i + 1, count):
			var next_j := (j + 1) % count
			if i == j or next_i == j or next_j == i:
				continue
			if _segments_intersect(points[i], points[next_i], points[j], points[next_j]):
				return false
	return true

func _notify_layout() -> void:
	var parent_node := get_parent()
	if parent_node == null:
		return
	var layout_node := parent_node.get_parent()
	if layout_node is CanvasItem:
		(layout_node as CanvasItem).queue_redraw()
	if layout_node != null and layout_node.has_method("_schedule_debug"):
		layout_node.call("_schedule_debug")
