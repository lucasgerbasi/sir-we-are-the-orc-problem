extends Control

# One ability slot of the AbilityBar. The slot draws itself, handles mouse
# clicks and reads its state from the bar it belongs to.

const ThemeKit = preload("res://CampTheme.gd")
const HANDJET = preload("res://Handjet-VariableFont_ELGR,ELSH,wght.ttf")
const Abilities = preload("res://Abilities.gd")

const RADIUS := 25.0
const HOTKEYS := ["1", "2", "3"]

@export_range(0, 2) var index := 0

var bar: Control

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	if bar == null:
		bar = get_parent().get_parent()
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)

func _center() -> Vector2:
	return Vector2(size.x * 0.5, 36.0)

func _on_mouse_entered() -> void:
	if bar != null:
		bar.hovered = index
		queue_redraw()

func _on_mouse_exited() -> void:
	if bar != null and bar.hovered == index:
		bar.hovered = -1
		queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if bar == null:
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if bar.try_activate(index):
				accept_event()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if bar.cancel():
				accept_event()

func _process(_delta: float) -> void:
	if is_visible_in_tree():
		queue_redraw()

func _draw() -> void:
	if bar == null:
		return
	var font := HANDJET
	var c := _center()
	var id: String = bar.slots[index]
	var def: Dictionary = Abilities.get_def(id)
	var has_ability := not def.is_empty()
	var col: Color = def.get("color", ThemeKit.MUTED) if has_ability else Color(ThemeKit.MUTED, 0.45)
	var active: bool = bar.active
	var editable: bool = bar.editable
	var cooling: bool = active and bar.cooldown_left[index] > 0.0
	var running: bool = active and bar.active_left[index] > 0.0
	var is_armed: bool = active and bar.armed == index
	var hover: bool = bar.hovered == index and (editable or (not cooling and has_ability))
	draw_circle(c + Vector2(0, 3), RADIUS + 2.0, Color(0.03, 0.05, 0.04, 0.5))
	draw_circle(c, RADIUS, Color("1b2c22") if not (hover or is_armed) else Color("263d2f"))
	if has_ability:
		draw_arc(c, RADIUS - 1.0, 0, TAU, 40, Color(col, 0.85 if not cooling else 0.28), 2.0, true)
		if editable and hover:
			var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.01)
			draw_circle(c, RADIUS - 2.0, Color(col, 0.10 + 0.08 * pulse))
		_draw_icon(str(def.icon), c, col if not cooling else Color(col, 0.32))
		draw_arc(c, RADIUS + 4.0, 0, TAU, 48, Color(0.04, 0.07, 0.05, 0.6), 4.0, true)
		if cooling:
			if bool(def.get("once", false)):
				draw_arc(c, RADIUS + 4.0, 0, TAU, 48, Color(col, 0.35), 4.0, true)
				draw_string(font, c + Vector2(-28, 6), "USED", HORIZONTAL_ALIGNMENT_CENTER, 56, 18, Color(col, 0.85))
			else:
				var total_cd: float = maxf(0.1, float(def.cooldown) * bar.cooldown_scale)
				var frac := clampf(bar.cooldown_left[index] / total_cd, 0.0, 1.0)
				draw_arc(c, RADIUS + 4.0, -PI * 0.5, -PI * 0.5 + TAU * frac, 48, Color(col, 0.96), 4.0, true)
				draw_string(font, c + Vector2(-20, 8), "%d" % ceili(bar.cooldown_left[index]), HORIZONTAL_ALIGNMENT_CENTER, 40, 24, ThemeKit.INK)
		else:
			draw_arc(c, RADIUS + 4.0, 0, TAU, 48, Color(col, 0.94), 4.0, true)
			if running:
				draw_arc(c, RADIUS + 9.0, 0, TAU, 48, Color(col, 0.4), 2.0, true)
		if is_armed or (editable and hover):
			var pulse2 := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012)
			draw_arc(c, RADIUS + 9.0 + 2.0 * pulse2, 0, TAU, 48, Color(col, 0.55 + 0.4 * pulse2), 2.5, true)
	else:
		for k in range(8):
			var a0 := TAU * float(k) / 8.0
			draw_arc(c, RADIUS - 1.0, a0, a0 + TAU / 16.0, 6, Color(ThemeKit.MUTED, 0.34 if not editable else 0.6), 2.0, true)
		if editable:
			var plus_col := Color(ThemeKit.GOLD, 0.9) if hover else Color(ThemeKit.MUTED, 0.8)
			draw_line(c + Vector2(-7, 0), c + Vector2(7, 0), plus_col, 2.5, true)
			draw_line(c + Vector2(0, -7), c + Vector2(0, 7), plus_col, 2.5, true)
			if hover:
				draw_arc(c, RADIUS + 4.0, 0, TAU, 40, Color(ThemeKit.GOLD, 0.55), 2.0, true)
		else:
			_draw_lock(c, Color(ThemeKit.MUTED, 0.6))
	var badge := c + Vector2(RADIUS * 0.78, -RADIUS * 0.78)
	draw_circle(badge, 9.0, Color("0e1a14"))
	var badge_col := Color(col, 0.85) if has_ability else Color(ThemeKit.MUTED, 0.6)
	draw_arc(badge, 9.0, 0, TAU, 20, badge_col, 1.2, true)
	draw_string(font, badge + Vector2(-10, 5.5), HOTKEYS[index], HORIZONTAL_ALIGNMENT_CENTER, 20, 16, ThemeKit.INK)
	var label := str(def.name) if has_ability else ("Add ability" if editable else "Empty")
	draw_string(font, c + Vector2(-65, RADIUS + 24.0), label, HORIZONTAL_ALIGNMENT_CENTER, 130, 18, Color(col, 0.95) if has_ability and not cooling else Color(ThemeKit.MUTED, 0.8 if editable else 0.7))

func _draw_lock(c: Vector2, col: Color) -> void:
	draw_arc(c + Vector2(0, -4), 4.5, PI, TAU, 12, col, 2.0, true)
	draw_rect(Rect2(c + Vector2(-6, -3), Vector2(12, 10)), col, false, 2.0)
	draw_circle(c + Vector2(0, 1.5), 1.4, col)

func _draw_icon(icon: String, c: Vector2, col: Color) -> void:
	match icon:
		"banner":
			draw_line(c + Vector2(-6, 15), c + Vector2(-6, -15), col, 3.0, true)
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(-6, -15), c + Vector2(12, -9), c + Vector2(4, -4),
				c + Vector2(12, 1), c + Vector2(-6, 2),
			]), col)
			draw_line(c + Vector2(-13, 15), c + Vector2(1, 15), col, 2.5, true)
			draw_circle(c + Vector2(-6, -16), 2.6, col)
		"rock":
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(-11, 5), c + Vector2(-7, -8), c + Vector2(2, -12),
				c + Vector2(11, -4), c + Vector2(9, 8), c + Vector2(0, 12),
				c + Vector2(-8, 10),
			]), col)
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(-6, 0), c + Vector2(1, -7), c + Vector2(6, -2), c + Vector2(0, 2),
			]), Color("1b2c22"))
		"warboss":
			draw_circle(c + Vector2(0, -1), 9.0, col)
			draw_rect(Rect2(c + Vector2(-5, 5), Vector2(10, 7)), col)
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(-8, -6), c + Vector2(-16, -12), c + Vector2(-11, -2),
			]), col)
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(8, -6), c + Vector2(16, -12), c + Vector2(11, -2),
			]), col)
			draw_circle(c + Vector2(-3.5, -1), 2.0, Color("1b2c22"))
			draw_circle(c + Vector2(3.5, -1), 2.0, Color("1b2c22"))
		"horde":
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(-13, -6), c + Vector2(-5, -4), c + Vector2(-7, 4),
			]), col)
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(13, -6), c + Vector2(5, -4), c + Vector2(7, 4),
			]), col)
			draw_circle(c + Vector2(0, -1), 9.0, col)
			draw_circle(c + Vector2(-3.4, -2), 1.7, Color("1b2c22"))
			draw_circle(c + Vector2(3.4, -2), 1.7, Color("1b2c22"))
			draw_line(c + Vector2(0, -7), c + Vector2(0, 2), col, 1.6, true)
		_:
			draw_circle(c, 8.0, col)
