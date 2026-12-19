extends Control

# Full screen mutation node tree. Draws the whole tree in _draw and uses a
# side panel for node details and buying ranks.

const Progress = preload("res://Progression.gd")
const ThemeKit = preload("res://CampTheme.gd")

const PANEL_WIDTH := 356.0
const HEADER_HEIGHT := 66.0
const MINOR_RADIUS := 13.0
const NOTABLE_RADIUS := 19.0
const MAJOR_HALF := 31.0
const BRANCH_NAMES := {
	"amber": "AMBER BRANCH",
	"green": "GREEN BRANCH",
	"orange": "ORANGE BRANCH",
	"yellow": "YELLOW BRANCH",
	"cyan": "CYAN BRANCH",
	"purple": "PURPLE BRANCH",
}

signal close_requested
signal changed

var progress: Progress
var selected := ""
var hovered := ""
var pan := Vector2.ZERO
var zoom_level := 1.0
var dragging := false
var speckles: Array[Vector2] = []
var detail_kind: Label
var detail_title: Label
var detail_body: Label
var detail_status: Label
var buy: Button
var refund: Button

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	var rng := RandomNumberGenerator.new()
	rng.seed = 4471
	for i in range(190):
		speckles.append(Vector2(rng.randf(), rng.randf()))
	_build_panel()
	selected = "quick_feet"
	refresh()

func _build_panel() -> void:
	var panel := PanelContainer.new()
	add_child(panel)
	panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	panel.offset_left = -(PANEL_WIDTH - 16)
	panel.offset_right = -16
	panel.offset_top = HEADER_HEIGHT + 16
	panel.offset_bottom = -22
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	ThemeKit.panel(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)
	column.add_child(ThemeKit.label("NODE DETAILS", 14, ThemeKit.GOLD))
	detail_kind = ThemeKit.label("", 12, ThemeKit.MUTED)
	column.add_child(detail_kind)
	detail_title = ThemeKit.label("", 24)
	detail_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(detail_title)
	detail_body = ThemeKit.label("", 15, ThemeKit.MUTED)
	detail_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(detail_body)
	detail_status = ThemeKit.label("", 14, ThemeKit.GOLD)
	detail_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(detail_status)
	buy = _button(column, "Buy rank", true)
	buy.pressed.connect(_buy)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(spacer)
	var tip := ThemeKit.label("Click a node to inspect it. Double-click a node to buy a rank. Drag to pan, wheel to zoom.", 12, ThemeKit.MUTED)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(tip)
	refund = _button(column, "Respec all")
	refund.pressed.connect(_refund)
	var close := _button(column, "Return to battlefield [Esc]")
	close.pressed.connect(func(): close_requested.emit())

func _button(parent: Node, text: String, primary: bool = false) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	ThemeKit.button(button, primary)
	parent.add_child(button)
	return button

func refresh() -> void:
	if not is_node_ready():
		return
	if not Progress.NODES.has(selected):
		selected = "quick_feet"
	var node: Dictionary = Progress.NODES[selected]
	var rank := progress.node_rank(selected)
	var maximum := int(node.max)
	detail_kind.text = "%s  ·  %s" % [str(node.kind).to_upper(), BRANCH_NAMES.get(node.branch, "")]
	detail_title.text = str(node.name)
	detail_body.text = str(node.desc)
	var requirement: String = node.requires
	if rank >= maximum:
		detail_status.text = "Maxed  ·  rank %d / %d" % [rank, maximum]
	elif not requirement.is_empty() and not progress.has(requirement):
		detail_status.text = "Requires %s" % str(Progress.NODES[requirement].name)
	else:
		detail_status.text = "Rank %d / %d   ·   Next rank: %d Scrap" % [rank + 1, maximum, progress.node_cost(selected)]
	buy.text = "Maxed" if rank >= maximum else ("Buy rank  ·  %d Scrap" % progress.node_cost(selected))
	buy.clip_text = true
	buy.disabled = not progress.can_buy_node(selected)
	refund.disabled = progress.ranks.is_empty()
	queue_redraw()

func _buy() -> void:
	if progress.buy_node(selected):
		refresh()
		changed.emit()

func _refund() -> void:
	progress.respec()
	refresh()
	changed.emit()

# ---- Geometry helpers -------------------------------------------------------

func _canvas_rect() -> Rect2:
	var width := maxf(200.0, size.x - PANEL_WIDTH - 30.0)
	return Rect2(18, HEADER_HEIGHT + 14, width, maxf(160.0, size.y - HEADER_HEIGHT - 34.0))

func _scale() -> float:
	var canvas := _canvas_rect()
	return minf(canvas.size.x / Progress.TREE_SIZE.x, canvas.size.y / Progress.TREE_SIZE.y) * zoom_level

func _to_screen(world: Vector2) -> Vector2:
	return _canvas_rect().get_center() + pan + (world - Progress.TREE_SIZE * 0.5) * _scale()

func _to_world(screen: Vector2) -> Vector2:
	return Progress.TREE_SIZE * 0.5 + (screen - _canvas_rect().get_center() - pan) / _scale()

func _node_radius(id: String) -> float:
	var kind: String = Progress.NODES[id].kind
	if kind == "major":
		return MAJOR_HALF * 0.86
	if kind == "notable":
		return NOTABLE_RADIUS
	return MINOR_RADIUS

func _node_at(screen: Vector2) -> String:
	var best := ""
	var best_distance := INF
	for id in Progress.NODES:
		var p := _to_screen(Progress.NODES[id].pos)
		var reach := _node_radius(id) * _scale() + 7.0
		var d := p.distance_to(screen)
		if d <= reach and d < best_distance:
			best_distance = d
			best = id
	return best

func _zoom_at(position: Vector2, factor: float) -> void:
	var before := _to_world(position)
	var old_scale := _scale()
	zoom_level = clampf(zoom_level * factor, 0.8, 2.6)
	pan += (old_scale - _scale()) * (before - Progress.TREE_SIZE * 0.5)
	queue_redraw()

# ---- Input ------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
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
					selected = id
					if event.double_click:
						_buy()
					refresh()
		elif event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_MIDDLE:
			dragging = event.pressed
	elif event is InputEventMouseMotion:
		hovered = _node_at(event.position)
		if dragging:
			pan += event.relative
		queue_redraw()

func _process(_delta: float) -> void:
	if visible:
		queue_redraw()

# ---- Drawing ----------------------------------------------------------------

func _draw() -> void:
	var font := ThemeDB.fallback_font
	draw_rect(Rect2(Vector2.ZERO, size), Color("0c1a26"))
	for i in range(speckles.size()):
		var p := speckles[i] * size
		draw_circle(p, 1.0 + float(i % 3), Color(0.45, 0.68, 0.85, 0.05 + 0.03 * float(i % 2)))
	_draw_header(font)
	if progress == null:
		return
	_draw_tree(font)
	_draw_footer(font)

func _draw_header(font: Font) -> void:
	draw_rect(Rect2(0, 0, size.x, HEADER_HEIGHT), Color("08131c"))
	draw_line(Vector2(0, HEADER_HEIGHT), Vector2(size.x, HEADER_HEIGHT), Color("1f3a4a"), 2)
	draw_string(font, Vector2(24, 42), "MUTATION TREE", HORIZONTAL_ALIGNMENT_LEFT, -1, 26, ThemeKit.INK)
	var x := size.x - 20.0
	x = _draw_chip(font, x, "RANKS  %d / %d" % [progress.owned_rank_count(), progress.total_rank_count()], ThemeKit.GREEN)
	x = _draw_chip(font, x, "NODES  %d / %d" % [progress.owned_node_count(), Progress.NODES.size()], Color("9fc0dd"))
	_draw_chip(font, x, "SCRAP  %d" % progress.bank, ThemeKit.GOLD)

func _draw_chip(font: Font, right: float, text: String, color: Color) -> float:
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 30.0
	var rect := Rect2(right - width, 17, width, 32)
	draw_rect(rect, Color("122838"))
	draw_rect(rect, color, false, 1.5)
	draw_circle(Vector2(rect.position.x + 14, rect.position.y + 16), 4.5, color)
	draw_string(font, Vector2(rect.position.x + 24, rect.position.y + 21), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, ThemeKit.INK)
	return right - width - 10.0

func _draw_footer(font: Font) -> void:
	var hint := "LMB: select / drag   Double-click: buy rank   Wheel: zoom   WASD: pan"
	draw_string(font, Vector2(22, size.y - 14), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ThemeKit.MUTED)

func _draw_tree(font: Font) -> void:
	var s := _scale()
	# Connections first so nodes stay on top.
	for id in Progress.NODES:
		var node: Dictionary = Progress.NODES[id]
		var from_world: Vector2
		if str(node.requires).is_empty():
			from_world = Vector2(800, 450)
		else:
			from_world = Progress.NODES[node.requires].pos
		var color: Color = Progress.BRANCH_COLORS[node.branch]
		var owned := progress.has(id)
		var open := progress.prerequisite_met(id)
		var line_color := color if owned else (Color(color, 0.55) if open else Color("33485a"))
		var a := _to_screen(from_world)
		var b := _to_screen(node.pos)
		var mid := (a + b) * 0.5
		var bend := (b - a).orthogonal() * 0.10
		var points := PackedVector2Array()
		for step in range(13):
			var t := float(step) / 12.0
			points.append(a * (1 - t) * (1 - t) + (mid + bend) * 2 * (1 - t) * t + b * t * t)
		draw_polyline(points, line_color, 3.0 if owned else 2.0, true)
	# Root node.
	var root_pos := _to_screen(Vector2(800, 450))
	_draw_root(font, root_pos, s)
	# Nodes.
	for id in Progress.NODES:
		var node: Dictionary = Progress.NODES[id]
		_draw_node(font, id, node, _to_screen(node.pos), s)

func _draw_root(font: Font, p: Vector2, s: float) -> void:
	var r := 34.0 * s
	draw_circle(p, r * 1.35, Color(0.78, 0.85, 0.54, 0.10))
	draw_circle(p, r, Color("1c3040"))
	draw_arc(p, r, 0, TAU, 48, Progress.BRANCH_COLORS.root, 3.0, true)
	# Camp tent glyph.
	var c := Color("c8d98a")
	draw_colored_polygon(PackedVector2Array([p + Vector2(-14, 10) * s, p + Vector2(0, -14) * s, p + Vector2(14, 10) * s]), Color("2c4a3a"))
	draw_polyline(PackedVector2Array([p + Vector2(-14, 10) * s, p + Vector2(0, -14) * s, p + Vector2(14, 10) * s, p + Vector2(-14, 10) * s]), c, 2.5, true)
	draw_line(p + Vector2(0, -14) * s, p + Vector2(0, 10) * s, c, 2.0, true)
	draw_string(font, p + Vector2(-60, 56) * Vector2(1, 1), "CAMP", HORIZONTAL_ALIGNMENT_CENTER, 120, 13, c)

func _draw_node(font: Font, id: String, node: Dictionary, p: Vector2, s: float) -> void:
	var kind: String = node.kind
	var color: Color = Progress.BRANCH_COLORS[node.branch]
	var rank := progress.node_rank(id)
	var owned := rank > 0
	var open := progress.prerequisite_met(id)
	var affordable := progress.can_buy_node(id)
	var is_selected := id == selected
	var is_hovered := id == hovered
	var glow := color if owned else (Color(color, 0.7) if open else Color("4a5b69"))
	if kind == "major":
		var half := MAJOR_HALF * s
		if is_selected or is_hovered:
			draw_rect(Rect2(p - Vector2(half + 7, half + 7), Vector2(half + 7, half + 7) * 2.0), Color(color, 0.18))
		draw_rect(Rect2(p - Vector2(half, half), Vector2(half, half) * 2.0), Color("122434") if not owned else Color("17303a"))
		draw_rect(Rect2(p - Vector2(half - 5, half - 5), Vector2(half - 5, half - 5) * 2.0), Color(color, 0.10) if not owned else Color(color, 0.22))
		draw_rect(Rect2(p - Vector2(half, half), Vector2(half, half) * 2.0), glow if (owned or open) else Color("3c4d5b"), false, 3.0 if is_selected else 2.0)
		if owned:
			draw_rect(Rect2(p - Vector2(half, half), Vector2(half, half) * 2.0), color, false, 2.0)
		_glyph(str(node.glyph), p, 15.0 * s, color if owned else (Color(color, 0.8) if open else Color("66788a")))
		var name: String = str(node.name).to_upper()
		draw_string(font, p + Vector2(-95, half + 22.0), name, HORIZONTAL_ALIGNMENT_CENTER, 190, 13, ThemeKit.INK if owned else (ThemeKit.MUTED if open else Color("6c7f90")))
		_draw_rank_pips(p + Vector2(0, half + 30.0), s, rank, int(node.max), color, owned)
		if affordable:
			draw_circle(p + Vector2(half - 2, -half + 2), 6.0 * maxf(0.8, s), ThemeKit.GOLD)
		elif is_selected:
			draw_arc(p, half + 12.0, 0, TAU, 48, Color(color, 0.6), 2.0, true)
	elif kind == "notable":
		var r := NOTABLE_RADIUS * s
		if is_selected or is_hovered:
			draw_circle(p, r * 1.7, Color(color, 0.16))
		var diamond := PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0)])
		draw_colored_polygon(diamond, Color(color, 0.30) if owned else Color("13293a"))
		var outline := PackedVector2Array([diamond[0], diamond[1], diamond[2], diamond[3], diamond[0]])
		draw_polyline(outline, glow if (owned or open) else Color("3c4d5b"), 2.5 if is_selected else 2.0, true)
		_glyph(str(node.glyph), p, 9.0 * s, color if owned else (Color(color, 0.8) if open else Color("66788a")))
		_draw_rank_pips(p + Vector2(0, r + 11.0), s, rank, int(node.max), color, owned)
		if affordable:
			draw_circle(p + Vector2(r, -r), 5.0 * maxf(0.8, s), ThemeKit.GOLD)
		if is_hovered or is_selected:
			_name_tag(font, p, r + 22.0, str(node.name), color)
	else:
		var r := MINOR_RADIUS * s
		if is_selected or is_hovered:
			draw_circle(p, r * 1.75, Color(color, 0.16))
		draw_circle(p, r, color if owned else Color("13293a"))
		draw_arc(p, r, 0, TAU, 28, glow if (owned or open) else Color("3c4d5b"), 2.5 if is_selected else 2.0, true)
		draw_circle(p, r * 0.36, Color("0e1c28") if owned else (Color(color, 0.45) if open else Color("40525f")))
		_draw_rank_pips(p + Vector2(0, r + 9.0), s, rank, int(node.max), color, owned)
		if affordable:
			draw_circle(p + Vector2(r * 0.9, -r * 0.9), 5.0 * maxf(0.8, s), ThemeKit.GOLD)
		if is_hovered or is_selected:
			_name_tag(font, p, r + 22.0, str(node.name), color)

func _draw_rank_pips(center: Vector2, s: float, rank: int, maximum: int, color: Color, owned: bool) -> void:
	if maximum <= 1 and not owned:
		return
	var gap := 8.0 * maxf(0.75, s)
	var start := center.x - gap * float(maximum - 1) * 0.5
	for i in range(maximum):
		var pip := Vector2(start + gap * float(i), center.y)
		if i < rank:
			draw_circle(pip, 2.6 * maxf(0.75, s), color)
		else:
			draw_arc(pip, 2.4 * maxf(0.75, s), 0, TAU, 10, Color(color, 0.45), 1.4, true)

func _name_tag(font: Font, p: Vector2, offset_y: float, text: String, color: Color) -> void:
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 14.0
	var rect := Rect2(p.x - width * 0.5, p.y + offset_y - 11.0, width, 18.0)
	draw_rect(rect, Color(0.04, 0.09, 0.13, 0.92))
	draw_rect(rect, Color(color, 0.55), false, 1.0)
	draw_string(font, Vector2(rect.position.x, rect.position.y + 13.0), text, HORIZONTAL_ALIGNMENT_CENTER, width, 12, ThemeKit.INK)

func _glyph(glyph: String, c: Vector2, r: float, col: Color) -> void:
	match glyph:
		"boot":
			for i in range(3):
				var x := c.x - r * 0.75 + float(i) * r * 0.55
				draw_polyline(PackedVector2Array([Vector2(x - r * 0.22, c.y - r * 0.55), Vector2(x + r * 0.2, c.y), Vector2(x - r * 0.22, c.y + r * 0.55)]), col, 2.5, true)
		"hide":
			draw_circle(c, r * 0.72, col)
			draw_circle(c + Vector2(-r * 0.6, -r * 0.62), r * 0.3, col)
			draw_circle(c + Vector2(r * 0.6, -r * 0.62), r * 0.3, col)
			draw_circle(c + Vector2(0, r * 0.1), r * 0.32, Color("122434"))
		"runner":
			draw_colored_polygon(PackedVector2Array([c + Vector2(r * 0.2, -r), c + Vector2(-r * 0.65, r * 0.12), c + Vector2(-r * 0.05, r * 0.12), c + Vector2(-r * 0.3, r), c + Vector2(r * 0.68, -r * 0.18), c + Vector2(r * 0.08, -r * 0.18)]), col)
		"coin":
			draw_circle(c, r * 0.82, col)
			draw_circle(c, r * 0.5, Color("122434"))
			draw_line(c + Vector2(0, -r * 0.42), c + Vector2(0, r * 0.42), col, 2.0)
		"shield":
			var shape := PackedVector2Array([c + Vector2(0, -r * 0.95), c + Vector2(r * 0.78, -r * 0.62), c + Vector2(r * 0.7, r * 0.18), c + Vector2(0, r), c + Vector2(-r * 0.7, r * 0.18), c + Vector2(-r * 0.78, -r * 0.62)])
			draw_colored_polygon(shape, Color(col, 0.35))
			shape.append(shape[0])
			draw_polyline(shape, col, 2.5, true)
			draw_line(c + Vector2(0, -r * 0.85), c + Vector2(0, r * 0.85), col, 2.0)
		"jaws":
			draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.85, -r * 0.5), c + Vector2(-r * 0.15, -r * 0.5), c + Vector2(-r * 0.5, r * 0.25)]), col)
			draw_colored_polygon(PackedVector2Array([c + Vector2(r * 0.85, -r * 0.5), c + Vector2(r * 0.15, -r * 0.5), c + Vector2(r * 0.5, r * 0.25)]), col)
			draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.45, r * 0.35), c + Vector2(0, r * 0.35), c + Vector2(-r * 0.22, r * 0.95)]), col)
			draw_colored_polygon(PackedVector2Array([c + Vector2(r * 0.45, r * 0.35), c + Vector2(0, r * 0.35), c + Vector2(r * 0.22, r * 0.95)]), col)
		"moon":
			draw_arc(c, r * 0.7, 0.55, 5.75, 18, col, 3.0, true)
			draw_circle(c + Vector2(r * 0.55, -r * 0.35), r * 0.16, col)
		"heart":
			draw_circle(c + Vector2(-r * 0.38, -r * 0.22), r * 0.42, col)
			draw_circle(c + Vector2(r * 0.38, -r * 0.22), r * 0.42, col)
			draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.78, 0), c + Vector2(r * 0.78, 0), c + Vector2(0, r * 0.9)]), col)
		"claw":
			for i in range(3):
				var x := c.x + (float(i) - 1.0) * r * 0.5
				draw_line(Vector2(x + r * 0.18, c.y - r * 0.8), Vector2(x - r * 0.18, c.y + r * 0.8), col, 2.5, true)
		_:
			draw_circle(c, r * 0.4, col)
