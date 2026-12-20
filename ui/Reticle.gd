extends Control

# Child of the HUD. Draws the ability targeting reticle, the area preview ring
# and the hint line while a ground ability waits for a click.

const ThemeKit = preload("res://CampTheme.gd")
const Abilities = preload("res://Abilities.gd")

var hud: Control

func _ready() -> void:
	hud = get_parent()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

func _process(_delta: float) -> void:
	var armed: bool = hud.phase == 1 and hud.ability_bar != null and hud.ability_bar.armed >= 0
	visible = armed
	if armed:
		queue_redraw()

func _draw() -> void:
	var bar = hud.ability_bar
	if bar == null or not bar.active or bar.armed < 0:
		return
	var slot: int = bar.armed
	if slot >= bar.slots.size():
		return
	var id: String = bar.slots[slot]
	var def: Dictionary = Abilities.get_def(id)
	if def.is_empty():
		return
	var font := ThemeDB.fallback_font
	var mouse := get_local_mouse_position()
	var invalid_reason := ""
	if hud.target_validator.is_valid() and hud.world_mouse_getter.is_valid():
		invalid_reason = str(hud.target_validator.call(id, hud.world_mouse_getter.call()))
	var col: Color = ThemeKit.DANGER if not invalid_reason.is_empty() else ThemeKit.ACCENT

	draw_arc(mouse, 20.0, 0, TAU, 32, col, 1.5, true)
	draw_line(mouse + Vector2(-28, 0), mouse + Vector2(-10, 0), col, 1.0, true)
	draw_line(mouse + Vector2(10, 0), mouse + Vector2(28, 0), col, 1.0, true)
	draw_line(mouse + Vector2(0, -28), mouse + Vector2(0, -10), col, 1.0, true)
	draw_line(mouse + Vector2(0, 10), mouse + Vector2(0, 28), col, 1.0, true)

	var xf := get_viewport().get_canvas_transform()
	var preview_radius := 0.0
	if id == Abilities.BANNER:
		preview_radius = Abilities.BANNER_RADIUS * (hud.progress.banner_radius_multiplier() if hud.progress != null else 1.0)
	elif id == Abilities.ROCK_LOBBER:
		preview_radius = Abilities.ROCK_RADIUS
	elif id == Abilities.WARBOSS:
		preview_radius = Abilities.WARBOSS_RADIUS
	elif id == Abilities.CALL_HORDE:
		preview_radius = 55.0
	if preview_radius > 0.0:
		draw_arc(mouse, preview_radius * xf.get_scale().x, 0, TAU, 48, Color(col, 0.4), 1.0, true)

	var label := invalid_reason if not invalid_reason.is_empty() else ("%s: [LMB] Cast | [RMB/Esc] Cancel" % str(def.name))
	var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 16.0
	var rect := Rect2(size.x * 0.5 - width * 0.5, size.y - 146.0, width, 20.0)
	draw_rect(rect, ThemeKit.BG_PANEL)
	draw_rect(rect, col, false, 1.0)
	draw_string(font, rect.position + Vector2(0, 14), label, HORIZONTAL_ALIGNMENT_CENTER, width, 11, ThemeKit.TEXT)
