@tool
extends EditorPlugin

## Map Painter for MapLayout scenes.
## Lasso draws a freehand filled region. Polygon mode places exact straight-edged
## vertices, then fills the closed shape. No stroke/ribbon geometry is generated.

const Layout = preload("res://MapLayout.gd")
const Region = preload("res://TerrainRegion.gd")

const MODE_LASSO := 0
const MODE_POLYGON := 1
const MIN_POINT_DISTANCE := 3.0
const CLOSE_SCREEN_PIXELS := 14.0
const GEOMETRY_EPSILON := 0.01

var toolbar := HBoxContainer.new()
var toggle := Button.new()
var shape_choice := OptionButton.new()
var mode_choice := OptionButton.new()
var finish_button := Button.new()
var hint := Label.new()

var layout: Node2D
var stroke := PackedVector2Array()
var drawing := false
var cursor_position := Vector2.ZERO

func _enter_tree() -> void:
	toolbar.name = "MapPainterToolbar"

	toggle.text = "Map Painter"
	toggle.toggle_mode = true
	toggle.tooltip_text = "Enable road, wall and terrain drawing in the 2D map viewport"
	toolbar.add_child(toggle)

	var shape_label := Label.new()
	shape_label.text = "Shape:"
	toolbar.add_child(shape_label)
	shape_choice.add_item("Road", Region.Kind.ROAD)
	shape_choice.add_item("Wall", Region.Kind.WALL)
	shape_choice.add_item("Rough Ground", Region.Kind.ROUGH_GROUND)
	shape_choice.select(0)
	shape_choice.custom_minimum_size.x = 112.0
	shape_choice.item_selected.connect(_on_toolbar_changed)
	toolbar.add_child(shape_choice)

	var mode_label := Label.new()
	mode_label.text = "Draw:"
	toolbar.add_child(mode_label)
	mode_choice.add_item("Lasso", MODE_LASSO)
	mode_choice.add_item("Polygon", MODE_POLYGON)
	mode_choice.select(0)
	mode_choice.custom_minimum_size.x = 105.0
	mode_choice.item_selected.connect(_on_mode_changed)
	toolbar.add_child(mode_choice)

	finish_button.text = "Finish Polygon"
	finish_button.tooltip_text = "Close the polygon using the points you've placed"
	finish_button.pressed.connect(_finish_polygon)
	toolbar.add_child(finish_button)

	hint.text = "Lasso: drag · Polygon: click corners, then Enter/right-click · Esc cancels"
	hint.add_theme_font_size_override("font_size", 11)
	toolbar.add_child(hint)

	add_control_to_container(CONTAINER_CANVAS_EDITOR_MENU, toolbar)
	toolbar.hide()
	toggle.toggled.connect(_on_toggled)
	_on_mode_changed(0)

func _exit_tree() -> void:
	remove_control_from_container(CONTAINER_CANVAS_EDITOR_MENU, toolbar)
	toolbar.queue_free()

func _find_layout(object: Object) -> Node2D:
	var node := object as Node
	while node != null:
		if node.get_script() == Layout:
			return node as Node2D
		node = node.get_parent()
	return null

func _handles(object: Object) -> bool:
	return _find_layout(object) != null

func _edit(object: Object) -> void:
	var found := _find_layout(object)
	if found != layout:
		_cancel_drawing()
	layout = found
	if is_instance_valid(layout) and layout.has_method("normalize_visual_layer_order"):
		layout.call("normalize_visual_layer_order")
	update_overlays()

func _make_visible(visible: bool) -> void:
	toolbar.visible = visible
	if not visible:
		toggle.button_pressed = false

func _on_toggled(enabled: bool) -> void:
	if not enabled:
		_cancel_drawing()
	update_overlays()

func _on_toolbar_changed(_index: int) -> void:
	_cancel_drawing()
	update_overlays()

func _on_mode_changed(_index: int) -> void:
	var polygon_mode := _selected_mode() == MODE_POLYGON
	finish_button.visible = polygon_mode
	if polygon_mode:
		hint.text = "Polygon: click each corner · click first point or press Enter/right-click to fill · Esc cancels"
	else:
		hint.text = "Lasso: hold left mouse and trace a closed shape · release to fill · Esc cancels"
	_cancel_drawing()
	update_overlays()

func _selected_mode() -> int:
	return mode_choice.get_selected_id()

func _selected_kind() -> int:
	return shape_choice.get_selected_id()

func _canvas_transform() -> Transform2D:
	return get_editor_interface().get_editor_viewport_2d().global_canvas_transform * layout.global_transform

func _event_position(event: InputEventMouse) -> Vector2:
	return _canvas_transform().affine_inverse() * event.position

func _forward_canvas_gui_input(event: InputEvent) -> bool:
	if not toggle.button_pressed or not is_instance_valid(layout):
		return false
	if get_editor_interface().get_edited_scene_root() != layout:
		return false

	if event is InputEventKey:
		var key_event := event as InputEventKey
		if key_event.pressed and not key_event.echo:
			if key_event.keycode == KEY_ESCAPE:
				_cancel_drawing()
				update_overlays()
				return true
			if key_event.keycode == KEY_ENTER or key_event.keycode == KEY_KP_ENTER:
				if _selected_mode() == MODE_POLYGON and drawing:
					_finish_polygon()
					return true

	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		var point := _event_position(mouse_event)
		cursor_position = point

		if mouse_event.button_index == MOUSE_BUTTON_RIGHT and mouse_event.pressed:
			if _selected_mode() == MODE_POLYGON and drawing:
				_finish_polygon()
			else:
				_cancel_drawing()
				update_overlays()
			return true

		if mouse_event.button_index == MOUSE_BUTTON_LEFT:
			if _selected_mode() == MODE_LASSO:
				if mouse_event.pressed:
					drawing = true
					stroke = PackedVector2Array([point])
					update_overlays()
				else:
					if drawing:
						_append_point(point, MIN_POINT_DISTANCE)
						_finish_lasso()
				return true

			if mouse_event.pressed:
				if not drawing:
					drawing = true
					stroke = PackedVector2Array([point])
				else:
					if stroke.size() >= 3 and _near_first_point(point):
						_finish_polygon()
						return true
					_append_point(point, MIN_POINT_DISTANCE)
					if mouse_event.double_click and stroke.size() >= 3:
						_finish_polygon()
				update_overlays()
			return true

	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		cursor_position = _event_position(motion)
		if drawing and _selected_mode() == MODE_LASSO and (motion.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			_append_point(cursor_position, MIN_POINT_DISTANCE)
		if drawing:
			update_overlays()
		return drawing

	return false

func _near_first_point(point: Vector2) -> bool:
	if stroke.is_empty():
		return false
	var transform := _canvas_transform()
	var screen_scale := maxf(0.001, transform.x.length())
	return point.distance_to(stroke[0]) <= CLOSE_SCREEN_PIXELS / screen_scale

func _append_point(point: Vector2, minimum_distance: float) -> void:
	if stroke.is_empty() or stroke[stroke.size() - 1].distance_to(point) >= minimum_distance:
		stroke.append(point)

func _finish_lasso() -> void:
	drawing = false
	var points := _clean_polygon(stroke)
	if _is_valid_polygon(points):
		_add_region(points, true)
	elif not stroke.is_empty():
		push_warning("Map Painter: lasso must form a simple closed area with at least three corners.")
	stroke.clear()
	update_overlays()

func _finish_polygon() -> void:
	if not drawing:
		return
	drawing = false
	var points := _clean_polygon(stroke)
	if _is_valid_polygon(points):
		_add_region(points, false)
	else:
		push_warning("Map Painter: polygon is too small, has duplicate corners, or crosses itself. No region was created.")
	stroke.clear()
	update_overlays()

func _cancel_drawing() -> void:
	drawing = false
	stroke.clear()

func _clean_polygon(source: PackedVector2Array) -> PackedVector2Array:
	var clean := PackedVector2Array()
	for point in source:
		if not is_finite(point.x) or not is_finite(point.y):
			continue
		if clean.is_empty() or clean[clean.size() - 1].distance_to(point) > 1.0:
			clean.append(point)
	if clean.size() > 1 and clean[0].distance_to(clean[clean.size() - 1]) <= 2.0:
		clean.remove_at(clean.size() - 1)

	var changed := true
	while changed and clean.size() >= 3:
		changed = false
		for i in range(clean.size()):
			var previous := clean[(i - 1 + clean.size()) % clean.size()]
			var current := clean[i]
			var next := clean[(i + 1) % clean.size()]
			var incoming := current - previous
			var outgoing := next - current
			if incoming.length_squared() < 1.0 or outgoing.length_squared() < 1.0:
				clean.remove_at(i)
				changed = true
				break
			if absf(incoming.cross(outgoing)) <= 0.02 * incoming.length() * outgoing.length() and incoming.dot(outgoing) >= 0.0:
				clean.remove_at(i)
				changed = true
				break
	return clean

func _polygon_area_twice(points: PackedVector2Array) -> float:
	var area := 0.0
	for i in range(points.size()):
		var next_index := (i + 1) % points.size()
		area += points[i].cross(points[next_index])
	return area

func _orientation(a: Vector2, b: Vector2, c: Vector2) -> float:
	return (b - a).cross(c - a)

func _point_on_segment(point: Vector2, a: Vector2, b: Vector2) -> bool:
	var ab := b - a
	var ap := point - a
	return absf(ab.cross(ap)) <= GEOMETRY_EPSILON and ap.dot(point - b) <= GEOMETRY_EPSILON

func _segments_intersect(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> bool:
	var o1 := _orientation(a, b, c)
	var o2 := _orientation(a, b, d)
	var o3 := _orientation(c, d, a)
	var o4 := _orientation(c, d, b)
	if ((o1 > GEOMETRY_EPSILON and o2 < -GEOMETRY_EPSILON) or (o1 < -GEOMETRY_EPSILON and o2 > GEOMETRY_EPSILON)) and ((o3 > GEOMETRY_EPSILON and o4 < -GEOMETRY_EPSILON) or (o3 < -GEOMETRY_EPSILON and o4 > GEOMETRY_EPSILON)):
		return true
	if absf(o1) <= GEOMETRY_EPSILON and _point_on_segment(c, a, b):
		return true
	if absf(o2) <= GEOMETRY_EPSILON and _point_on_segment(d, a, b):
		return true
	if absf(o3) <= GEOMETRY_EPSILON and _point_on_segment(a, c, d):
		return true
	if absf(o4) <= GEOMETRY_EPSILON and _point_on_segment(b, c, d):
		return true
	return false

func _is_valid_polygon(points: PackedVector2Array) -> bool:
	var count := points.size()
	if count < 3 or absf(_polygon_area_twice(points)) < 32.0:
		return false
	for i in range(count):
		var next_i := (i + 1) % count
		if points[i].distance_squared_to(points[next_i]) < 1.0:
			return false
		for j in range(i + 1, count):
			var next_j := (j + 1) % count
			# Adjacent edges are expected to share exactly one endpoint.
			if i == j or next_i == j or next_j == i:
				continue
			if _segments_intersect(points[i], points[next_i], points[j], points[next_j]):
				return false
	return true

func _ensure_group(group_name: String) -> Node2D:
	var parent := layout.get_node_or_null(group_name) as Node2D
	if parent == null:
		parent = Node2D.new()
		parent.name = group_name
		layout.add_child(parent)
		parent.owner = layout
	# New groups must participate in the map's explicit draw stack. A Roads
	# group appended after EnvironmentArt/DefensePosts would otherwise paint
	# over those objects even with z_index == 0.
	if layout.has_method("normalize_visual_layer_order"):
		layout.call("normalize_visual_layer_order")
	return parent

func _add_region(points: PackedVector2Array, smooth: bool) -> void:
	if not _is_valid_polygon(points):
		push_warning("Map Painter: invalid polygon was rejected before it reached Polygon2D.")
		return

	var region := Region.new()
	region.kind = _selected_kind()
	region.smooth_contour = smooth
	region.control_points = points

	var group_name := "Roads"
	var prefix := "Road"
	if region.kind == Region.Kind.WALL:
		group_name = "Walls"
		prefix = "Wall"
	elif region.kind == Region.Kind.ROUGH_GROUND:
		group_name = "Terrain"
		prefix = "RoughGround"
	var parent := _ensure_group(group_name)
	region.name = _next_region_name(group_name, prefix)
	# All map geometry lives on Z 0. The MapLayout sibling order places it
	# above the background and below walls, props, towers and runtime units.
	region.z_index = 0
	var undo := get_undo_redo()
	undo.create_action("Draw " + prefix)
	undo.add_do_method(parent, "add_child", region, true)
	undo.add_do_method(region, "set_owner", layout)
	undo.add_do_method(layout, "queue_redraw")
	undo.add_undo_method(parent, "remove_child", region)
	undo.add_undo_method(layout, "queue_redraw")
	undo.add_do_reference(region)
	undo.commit_action()

func _next_region_name(group_name: String, prefix: String) -> String:
	var parent := layout.get_node_or_null(group_name)
	var index := 1
	while parent != null and parent.has_node(prefix + str(index)):
		index += 1
	return prefix + str(index)

func _forward_canvas_draw_over_viewport(overlay: Control) -> void:
	if not drawing or not is_instance_valid(layout) or stroke.is_empty():
		return
	var transform := _canvas_transform()
	var line_color := Color("#70e7ff") if _selected_kind() == Region.Kind.ROAD else (Color("#f07b62") if _selected_kind() == Region.Kind.WALL else Color("#c5ad72"))
	var preview := PackedVector2Array()
	for point in stroke:
		preview.append(transform * point)

	if _selected_mode() == MODE_LASSO:
		if preview.size() >= 2:
			overlay.draw_polyline(preview, line_color, 2.0, true)
	else:
		var cursor_screen := transform * cursor_position
		if preview.size() == 1:
			overlay.draw_line(preview[0], cursor_screen, line_color, 2.0, true)
		else:
			var open_preview := preview.duplicate()
			open_preview.append(cursor_screen)
			overlay.draw_polyline(open_preview, line_color, 2.0, true)
			if stroke.size() >= 3:
				overlay.draw_line(cursor_screen, preview[0], Color(line_color.r, line_color.g, line_color.b, 0.55), 1.0, true)

	for screen_point in preview:
		overlay.draw_circle(screen_point, 4.0, line_color)
	if _selected_mode() == MODE_POLYGON and preview.size() >= 3:
		overlay.draw_circle(preview[0], 7.0, Color(1.0, 1.0, 1.0, 0.85), false, 1.5, true)
