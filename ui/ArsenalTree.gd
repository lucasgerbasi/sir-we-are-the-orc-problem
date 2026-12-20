extends Control

# Pan/zoom view of the upgrade tree. Child of the War Camp; draws the tree,
# handles mouse wheel zoom, drag pan and WASD/arrow keys, and reports the
# clicked node back to the camp.

const Progress = preload("res://Progression.gd")
const ThemeKit = preload("res://CampTheme.gd")

const PANEL_WIDTH := 340.0
const HEADER_HEIGHT := 54.0
const VIEW_SPAN := Vector2(1140.0, 700.0)

var camp: Control
var pan := Vector2.ZERO
var zoom_level := 1.0
var hovered := ""
var dragging := false

func _ready() -> void:
	camp = get_parent()
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE

func _canvas_rect() -> Rect2:
	var width := maxf(200.0, size.x - PANEL_WIDTH - 32.0)
	return Rect2(16, HEADER_HEIGHT + 10, width, maxf(160.0, size.y - HEADER_HEIGHT - 30.0))

func _scale() -> float:
	var canvas := _canvas_rect()
	return minf(canvas.size.x / VIEW_SPAN.x, canvas.size.y / VIEW_SPAN.y) * zoom_level

func _to_screen(world: Vector2) -> Vector2:
	return _canvas_rect().get_center() + pan + (world - Progress.TREE_SIZE * 0.5) * _scale()

func _to_world(screen: Vector2) -> Vector2:
	return Progress.TREE_SIZE * 0.5 + (screen - _canvas_rect().get_center() - pan) / _scale()

func _node_at(screen: Vector2) -> String:
	var best := ""
	var best_distance := INF
	for id in Progress.NODES:
		var p := _to_screen(Progress.NODES[id].pos)
		var d := p.distance_to(screen)
		if d <= 24.0 and d < best_distance:
			best_distance = d
			best = id
	return best

func _zoom_at(position: Vector2, factor: float) -> void:
	var before := _to_world(position)
	var old_scale := _scale()
	zoom_level = clampf(zoom_level * factor, 0.8, 2.4)
	pan += (old_scale - _scale()) * (before - Progress.TREE_SIZE * 0.5)
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if camp == null or camp.tab != "arsenal":
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_zoom_at(event.position, 1.12)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_zoom_at(event.position, 1.0 / 1.12)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
			if event.pressed:
				var id := _node_at(event.position)
				if id != "":
					camp.selected = id
					if event.double_click:
						camp._buy()
					camp.refresh()
		elif event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_MIDDLE:
			dragging = event.pressed
	elif event is InputEventMouseMotion:
		hovered = _node_at(event.position)
		if dragging:
			pan += event.relative
		queue_redraw()

func _process(delta: float) -> void:
	if not is_visible_in_tree() or camp == null or camp.tab != "arsenal":
		return
	var direction := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		direction.x -= 1
	if Input.is_physical_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		direction.x += 1
	if Input.is_physical_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		direction.y -= 1
	if Input.is_physical_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		direction.y += 1
	if direction != Vector2.ZERO:
		pan -= direction.normalized() * 550.0 * delta
		queue_redraw()

func _draw() -> void:
	if camp == null or camp.progress == null:
		return
	var font := ThemeDB.fallback_font
	var progress = camp.progress
	var canvas := _canvas_rect()
	draw_rect(canvas, ThemeKit.BG_PANEL)
	draw_rect(canvas, ThemeKit.BORDER, false, 1.0)

	for id in Progress.NODES:
		var node: Dictionary = Progress.NODES[id]
		var from_world: Vector2 = Progress.TREE_CENTER if str(node.requires).is_empty() else Progress.NODES[node.requires].pos
		var a := _to_screen(from_world)
		var b := _to_screen(node.pos)
		var owned: bool = progress.has(id)
		var col := ThemeKit.ACCENT if owned else ThemeKit.BORDER
		draw_line(a, b, col, 1.5 if owned else 1.0)

	var root_pos := _to_screen(Progress.TREE_CENTER)
	draw_rect(Rect2(root_pos - Vector2(16, 16), Vector2(32, 32)), ThemeKit.BG_BUTTON)
	draw_rect(Rect2(root_pos - Vector2(16, 16), Vector2(32, 32)), ThemeKit.BORDER_ACTIVE, false, 1.5)
	draw_string(font, root_pos + Vector2(-20, 28), "START", HORIZONTAL_ALIGNMENT_CENTER, 40, 10, ThemeKit.TEXT_MUTED)

	for id in Progress.NODES:
		var node: Dictionary = Progress.NODES[id]
		var p := _to_screen(node.pos)
		var rank: int = progress.node_rank(id)
		var owned: bool = rank > 0
		var open: bool = progress.prerequisite_met(id)
		var is_selected: bool = id == camp.selected
		var is_hovered: bool = id == hovered
		var is_trophy: bool = progress.node_currency(id) == "trophy"
		var node_size := Vector2(28, 28) if str(node.kind) == "major" else Vector2(22, 22)
		var rect := Rect2(p - node_size * 0.5, node_size)

		var bg_color := ThemeKit.BG_BUTTON if not owned else Color("#223326")
		var border_color := ThemeKit.BORDER
		if is_selected:
			border_color = ThemeKit.TEXT
		elif owned:
			border_color = ThemeKit.SUCCESS
		elif open:
			border_color = ThemeKit.ACCENT if not is_trophy else Color("#c99a4e")
		elif is_hovered:
			border_color = ThemeKit.BORDER_FOCUSED

		draw_rect(rect, bg_color)
		draw_rect(rect, border_color, false, 2.0 if is_selected else 1.0)

		var label_color := ThemeKit.TEXT if owned else (ThemeKit.TEXT_MUTED if open else ThemeKit.TEXT_DISABLED)
		draw_string(font, p + Vector2(-60, node_size.y * 0.5 + 13), str(node.name), HORIZONTAL_ALIGNMENT_CENTER, 120, 11, label_color)

		var rank_str := "%d/%d" % [rank, int(node.max)]
		draw_string(font, p + Vector2(-60, node_size.y * 0.5 + 24), rank_str, HORIZONTAL_ALIGNMENT_CENTER, 120, 10, ThemeKit.TEXT_MUTED)
