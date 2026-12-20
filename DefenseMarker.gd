@tool
extends Marker2D

# Editor marker for a human defender. Move it in the 2D editor to place an
# archer tower, warden, or knight barracks tower.

enum Kind { ARCHER_TOWER, WARDEN, KNIGHT_TOWER }

@export_enum("Archer Tower", "Warden", "Knight Tower") var kind: int = Kind.ARCHER_TOWER:
	set(value):
		kind = value
		queue_redraw()
# Archer: shoot range. Warden: cleave reach. Knight Tower: rally aggro radius.
@export_range(40.0, 400.0) var radius := 210.0:
	set(value):
		radius = value
		queue_redraw()
@export_range(0.2, 5.0) var interval := 1.0
@export_range(0.0, 5.0) var start_delay := 0.0
@export_range(1.0, 80.0) var health := 12.0
@export_range(1, 50) var damage := 2:
	set(value):
		damage = value
		queue_redraw()
# When enabled, Archer arrows and Warden swings kill ordinary Goblins in one shot.
# Armored specialists take the configured damage instead of being instantly killed.
@export var one_shot := false:
	set(value):
		one_shot = value
		queue_redraw()

@export_group("Knight Barracks")
@export_range(1, 6) var squad_size := 4:
	set(value):
		squad_size = value
		queue_redraw()
@export_range(1.0, 30.0) var respawn_time := 4.0
@export_range(1.0, 40.0) var soldier_health := 10.0

func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	var color := Color("9fc0dd")
	if kind == Kind.WARDEN:
		color = Color("e8a44e")
	elif kind == Kind.KNIGHT_TOWER:
		color = Color("d9c27a")
	draw_circle(Vector2.ZERO, radius, Color(color, 0.07))
	draw_arc(Vector2.ZERO, radius, 0, TAU, 64, Color(color, 0.55), 2, true)
	var text := ""
	match kind:
		Kind.ARCHER_TOWER:
			_draw_tower()
			text = "ARCHER TOWER   r %d   %s   %.2fs" % [roundi(radius), "1-SHOT" if one_shot else ("dmg %d" % damage), interval]
		Kind.WARDEN:
			_draw_warden()
			text = "WARDEN   reach %d   %s   %d hp" % [roundi(radius), "CLEAVE ALL" if one_shot else ("dmg %d" % damage), roundi(health)]
		Kind.KNIGHT_TOWER:
			_draw_barracks()
			text = "KNIGHT TOWER   x%d   aggro %d   %.1fs respawn" % [squad_size, roundi(radius), respawn_time]
	draw_string(ThemeDB.fallback_font, Vector2(-160, 40), text, HORIZONTAL_ALIGNMENT_CENTER, 320, 12, color)

func _draw_tower() -> void:
	draw_rect(Rect2(Vector2(-17, -17), Vector2(34, 34)), Color("4e5258"))
	draw_rect(Rect2(Vector2(-14, -14), Vector2(28, 28)), Color("9a9b93"))
	for corner in [Vector2(-17, -17), Vector2(9, -17), Vector2(-17, 9), Vector2(9, 9)]:
		draw_rect(Rect2(corner, Vector2(8, 8)), Color("c2c1b4"))
	draw_circle(Vector2.ZERO, 12.5, Color("5c4630"))
	draw_circle(Vector2.ZERO, 10.0, Color("8a6a45"))
	draw_circle(Vector2(-1.5, -1.5), 5.0, Color("31507a"))
	draw_circle(Vector2(-1.5, -1.5), 3.0, Color("e6c49a"))
	draw_line(Vector2.ZERO, Vector2(15, 0), Color("2b2f36"), 3.0, true)
	draw_arc(Vector2(19, 0), 8.0, -1.25, 1.25, 10, Color("d8c58e"), 2.0, true)
	draw_line(Vector2(0, -18), Vector2(0, -30), Color("2b2f36"), 2.0, true)
	draw_colored_polygon(PackedVector2Array([Vector2(0, -30), Vector2(11, -26.5), Vector2(0, -23)]), Color("8fb3d6"))

func _draw_warden() -> void:
	draw_circle(Vector2.ZERO, 16.0, Color("5b342e"))
	draw_circle(Vector2.ZERO, 13.5, Color("aeb7c2"))
	draw_arc(Vector2.ZERO, 11.0, 0, TAU, 24, Color("6d7784"), 2.0, true)
	draw_circle(Vector2(0, -2), 6.0, Color("84909d"))
	draw_line(Vector2(0, -8), Vector2(0, -18), Color("e8a44e"), 2.5, true)
	draw_colored_polygon(PackedVector2Array([Vector2(0, -18), Vector2(10, -13), Vector2(0, -9)]), Color("c45b3b"))
	var hand := Vector2(13, -2)
	draw_line(hand, hand + Vector2(20, -16), Color("e4e8ee"), 3.5, true)

func _draw_barracks() -> void:
	draw_rect(Rect2(Vector2(-19, -17), Vector2(38, 34)), Color("464a50"))
	draw_rect(Rect2(Vector2(-16, -14), Vector2(32, 28)), Color("8d8f88"))
	draw_rect(Rect2(Vector2(-12, -10), Vector2(24, 20)), Color("6a4b32"))
	draw_rect(Rect2(Vector2(-5, 6), Vector2(10, 11)), Color("261d17"))
	draw_line(Vector2(0, -18), Vector2(0, -31), Color("2b2f36"), 2.0, true)
	draw_colored_polygon(PackedVector2Array([Vector2(0, -31), Vector2(12, -27), Vector2(0, -23)]), Color("d9c27a"))
