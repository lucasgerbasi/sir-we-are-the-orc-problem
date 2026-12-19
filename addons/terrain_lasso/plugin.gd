@tool
extends EditorPlugin

const Layout = preload("res://MapLayout.gd")
const Region = preload("res://TerrainRegion.gd")

var toolbar := HBoxContainer.new()
var toggle := Button.new()
var kind := OptionButton.new()
var layout: Layout
var stroke := PackedVector2Array()
var drawing := false

func _enter_tree() -> void:
	toggle.text = "Terrain lasso"
	toggle.toggle_mode = true
	toggle.tooltip_text = "Draw a closed terrain outline in the 2D viewport"
	toolbar.add_child(toggle)
	kind.add_item("Main road", Region.Kind.MAIN_ROAD)
	kind.add_item("Detour", Region.Kind.DETOUR)
	kind.add_item("Wall", Region.Kind.WALL)
	toolbar.add_child(kind)
	add_control_to_container(CONTAINER_CANVAS_EDITOR_MENU, toolbar)
	toolbar.hide()
	toggle.toggled.connect(_on_toggled)

func _exit_tree() -> void:
	remove_control_from_container(CONTAINER_CANVAS_EDITOR_MENU, toolbar)
	toolbar.queue_free()

func _find_layout(object: Object) -> Layout:
	var node := object as Node
	while node != null:
		if node is Layout:
			return node as Layout
		node = node.get_parent()
	return null

func _handles(object: Object) -> bool:
	return _find_layout(object) != null

func _edit(object: Object) -> void:
	var found := _find_layout(object)
	if found != layout:
		drawing = false
		stroke.clear()
	layout = found
	update_overlays()

func _make_visible(visible: bool) -> void:
	toolbar.visible = visible
	if not visible:
		toggle.button_pressed = false

func _on_toggled(enabled: bool) -> void:
	if not enabled:
		drawing = false
		stroke.clear()
	update_overlays()

func _canvas_transform() -> Transform2D:
	return get_editor_interface().get_editor_viewport_2d().global_canvas_transform * layout.global_transform

func _forward_canvas_gui_input(event: InputEvent) -> bool:
	if not toggle.button_pressed or not is_instance_valid(layout):
		return false
	if get_editor_interface().get_edited_scene_root() != layout:
		return false
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		toggle.button_pressed = false
		return true
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var p: Vector2 = _canvas_transform().affine_inverse() * event.position
		if event.pressed:
			drawing = true
			stroke = PackedVector2Array([p])
		elif drawing:
			drawing = false
			if stroke.size() >= 3:
				_add_region()
			stroke.clear()
		update_overlays()
		return true
	if event is InputEventMouseMotion and drawing:
		var p: Vector2 = _canvas_transform().affine_inverse() * event.position
		if stroke[stroke.size() - 1].distance_to(p) >= 9.0:
			stroke.append(p)
			update_overlays()
		return true
	return false

func _add_region() -> void:
	if stroke[0].distance_to(stroke[stroke.size() - 1]) < 9.0:
		stroke.resize(stroke.size() - 1)
	if stroke.size() < 3 or Geometry2D.triangulate_polygon(stroke).is_empty():
		return
	var region := Region.new()
	region.kind = kind.get_selected_id()
	var parent := layout.get_node("Walls" if region.kind == Region.Kind.WALL else "Roads") as Node2D
	var to_parent := parent.global_transform.affine_inverse() * layout.global_transform
	var local_points := PackedVector2Array()
	for point in stroke:
		local_points.append(to_parent * point)
	region.control_points = local_points
	region.name = "Wall" if region.kind == Region.Kind.WALL else "Road"
	var undo := get_undo_redo()
	undo.create_action("Draw terrain region")
	undo.add_do_method(parent, "add_child", region, true)
	undo.add_do_method(region, "set_owner", layout)
	undo.add_do_method(layout, "queue_redraw")
	undo.add_undo_method(parent, "remove_child", region)
	undo.add_undo_method(layout, "queue_redraw")
	undo.add_do_reference(region)
	undo.commit_action()

func _forward_canvas_draw_over_viewport(overlay: Control) -> void:
	if not drawing or not is_instance_valid(layout) or stroke.size() < 2:
		return
	var points := PackedVector2Array()
	var transform := _canvas_transform()
	for p in stroke:
		points.append(transform * p)
	overlay.draw_polyline(points, Color("#70e7ff"), 2.0, true)
	overlay.draw_line(points[points.size() - 1], points[0], Color("#70e7ff80"), 1.0, true)
