extends Node2D

const ThemeKit = preload("res://CampTheme.gd")
const ACTIVE := 1
const VICTORY := 2
const DEFEAT := 3

var phase := 0
var gate_hp := 0
var gate_max_hp := 0
var reserve := 0
var active := 0
var bank := 0
var earned := 0
var test_mode := false
var fps := 0.0
var sim_ms := 0.0
var reason := ""
var blocked := false
var level := 1
var level_name := ""
var spawn_world := Vector2.ZERO
var gate_world := Vector2.ZERO

func update_display(new_phase: int, hp: int, max_hp: int, new_reserve: int, new_active: int, new_bank: int, new_earned: int, _allow_buy: bool, testing: bool, new_fps: float, new_sim_ms: float, new_reason: String, is_blocked: bool) -> void:
	phase = new_phase
	gate_hp = hp
	gate_max_hp = max_hp
	reserve = new_reserve
	active = new_active
	bank = new_bank
	earned = new_earned
	test_mode = testing
	fps = new_fps
	sim_ms = new_sim_ms
	reason = new_reason
	blocked = is_blocked
	queue_redraw()

func set_campaign(number: int, title: String) -> void:
	level = number
	level_name = title
	queue_redraw()

func set_markers(spawn: Vector2, gate: Vector2) -> void:
	spawn_world = spawn
	gate_world = gate

func _map_label(world: Vector2, title: String) -> void:
	var p := get_viewport().get_canvas_transform() * world
	var view := get_viewport_rect().size
	if p.x < 55 or p.x > view.x - 340 or p.y < 125 or p.y > view.y - 55:
		return
	var font := ThemeDB.fallback_font
	var width := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 16
	var r := Rect2(p + Vector2(-width * 0.5, -33), Vector2(width, 21))
	draw_rect(r, Color(0.055, 0.085, 0.065, 0.9))
	draw_string(font, r.position + Vector2(0, 15), title, HORIZONTAL_ALIGNMENT_CENTER, width, 13, ThemeKit.GOLD)

func _draw() -> void:
	var view := get_viewport_rect().size
	var font := ThemeDB.fallback_font
	var bg := Color(0.055, 0.085, 0.065, 0.94)
	draw_rect(Rect2(14, 14, 354, 73), bg)
	draw_rect(Rect2(14, 14, 4, 73), ThemeKit.GOLD)
	draw_string(font, Vector2(28, 39), "%d  /  %s" % [level, level_name], HORIZONTAL_ALIGNMENT_LEFT, -1, 20, ThemeKit.INK)
	draw_string(font, Vector2(28, 62), "Gate %d/%d   |   Field %d" % [gate_hp, gate_max_hp, active], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, ThemeKit.MUTED)
	draw_string(font, Vector2(28, 80), "%.0f FPS   |   Sim %.1f ms" % [fps, sim_ms], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ThemeKit.MUTED)
	if phase == ACTIVE or test_mode:
		draw_rect(Rect2(14, 97, 122, 26), bg)
		draw_string(font, Vector2(23, 115), "RAID ACTIVE" if phase == ACTIVE else "TEST MODE", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, ThemeKit.GREEN)
	elif phase == VICTORY or phase == DEFEAT:
		draw_rect(Rect2(14, 97, 354, 50), bg)
		draw_string(font, Vector2(28, 119), "VICTORY" if phase == VICTORY else "RAID ENDED", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, ThemeKit.GOLD)
		draw_string(font, Vector2(28, 138), "%s  +%d Scrap" % [reason, earned], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, ThemeKit.MUTED)
	if phase == 0 and not test_mode:
		_map_label(spawn_world, "SPAWN")
		_map_label(gate_world, "GATE")
	var hint := "WASD / middle or right drag: pan   Wheel: zoom   Tab: overview   F: follow"
	draw_rect(Rect2(14, view.y - 34, 505, 22), bg)
	draw_string(font, Vector2(22, view.y - 18), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ThemeKit.MUTED)
