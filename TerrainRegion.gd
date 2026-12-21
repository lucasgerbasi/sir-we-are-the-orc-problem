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

# Scene loading invokes exported-property setters while the scene is being
# deserialized, then _ready(). Cache the generated contour so smoothing and
# validation only run once per actual shape edit.
var _shape_cache_valid := false
var _cached_control_points := PackedVector2Array()
var _cached_smooth_contour := true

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

	var shape_changed := (
		not _shape_cache_valid
		or smooth_contour != _cached_smooth_contour
		or control_points != _cached_control_points
	)
	var points: PackedVector2Array
	if shape_changed:
		points = _build_region_polygon()
		polygon = points
		_cached_control_points = control_points.duplicate()
		_cached_smooth_contour = smooth_contour
		_shape_cache_valid = true
	else:
		points = polygon

	if points.size() < 3:
		_hide_generated_children()
		return
	if not is_inside_tree():
		return

	match kind:
		Kind.WALL:
			_ensure_wall_children(points)
			if is_instance_valid(shadow):
				shadow.show()
			if is_instance_valid(wall_cap):
				wall_cap.show()
		_:
			_hide_generated_children()

	_notify_layout()

func _build_region_polygon() -> PackedVector2Array:
	if control_points.size() < 3:
		return PackedVector2Array()

	if smooth_contour:
		var smoothed := _smooth_points(control_points)
		if _is_valid_polygon(smoothed):
			return smoothed

	# The unsmoothed authoring contour is the safe fallback for a lasso whose
	# curve handles create a folded contour. It is validated once, using the
	# engine's native triangulator rather than a GDScript O(n^2) edge-pair scan.
	if _is_valid_polygon(control_points):
		return control_points.duplicate()
	return PackedVector2Array()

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

func _is_valid_polygon(points: PackedVector2Array) -> bool:
	var count := points.size()
	if count < 3:
		return false

	var area := 0.0
	for i in range(count):
		var current := points[i]
		var next := points[(i + 1) % count]
		if not is_finite(current.x) or not is_finite(current.y):
			return false
		if current.distance_squared_to(next) < 1.0:
			return false
		area += current.cross(next)
	if absf(area) < 32.0:
		return false

	# Geometry2D triangulates in native code. The former nested GDScript loop
	# compared every edge against every other edge; smoothed large battlefield
	# contours could contain over a thousand vertices, making scene startup
	# effectively O(n^2) several times per region.
	return not Geometry2D.triangulate_polygon(points).is_empty()

func _notify_layout() -> void:
	var parent_node := get_parent()
	if parent_node == null:
		return
	var layout_node := parent_node.get_parent()
	if layout_node is CanvasItem:
		(layout_node as CanvasItem).queue_redraw()
	if layout_node != null and layout_node.has_method("_schedule_debug"):
		layout_node.call("_schedule_debug")
