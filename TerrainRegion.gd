@tool
extends Polygon2D

enum Kind { MAIN_ROAD, DETOUR, WALL }

@export var kind: Kind = Kind.MAIN_ROAD:
	set(value):
		kind = value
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
	color = Color("#52604e") if kind == Kind.WALL else Color("#b5a17b")
	if control_points.size() < 3:
		polygon = PackedVector2Array()
		if is_instance_valid(shadow):
			shadow.hide()
		if is_instance_valid(wall_cap):
			wall_cap.hide()
		return
	var curve := Curve2D.new()
	curve.bake_interval = 4.0
	var n := control_points.size()
	for i in range(n):
		var tangent := (control_points[(i + 1) % n] - control_points[(i + n - 1) % n]) / 6.0
		curve.add_point(control_points[i], -tangent, tangent)
	var tangent := (control_points[1] - control_points[n - 1]) / 6.0
	curve.add_point(control_points[0], -tangent, tangent)
	var points := curve.get_baked_points()
	if points.size() > 1 and points[0].distance_to(points[points.size() - 1]) < 0.1:
		points.resize(points.size() - 1)
	if Geometry2D.triangulate_polygon(points).is_empty():
		points = control_points
	polygon = points
	if not is_inside_tree():
		return
	if kind == Kind.WALL:
		if not is_instance_valid(shadow):
			shadow = Polygon2D.new()
			shadow.name = "TerrainShadow"
			shadow.show_behind_parent = true
			shadow.position = Vector2(0, 3)
			shadow.color = Color(0.12, 0.15, 0.10, 0.32)
			add_child(shadow, false, Node.INTERNAL_MODE_BACK)
		shadow.polygon = points
		shadow.show()
		if not is_instance_valid(wall_cap):
			wall_cap = Polygon2D.new()
			wall_cap.name = "WallSurface"
			wall_cap.color = Color("#78836a")
			add_child(wall_cap, false, Node.INTERNAL_MODE_BACK)
		var center := Vector2.ZERO
		for p in points:
			center += p
		center /= points.size()
		var inset := PackedVector2Array()
		for p in points:
			inset.append(center + (p - center) * 0.83 + Vector2(0, -2))
		wall_cap.polygon = inset
		wall_cap.show()
	else:
		if is_instance_valid(shadow):
			shadow.hide()
		if is_instance_valid(wall_cap):
			wall_cap.hide()
	var layout := get_parent().get_parent() if get_parent() != null else null
	if layout is CanvasItem:
		layout.queue_redraw()
	if layout != null and layout.has_method("_schedule_debug"):
		layout.call("_schedule_debug")
