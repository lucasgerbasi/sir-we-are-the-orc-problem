@tool
extends Marker2D

# Editor marker for a human defender. Move it in the 2D editor to place the
# tower or knight. The editor draws the unit and its reach so you can see it.

enum Kind { ARCHER_TOWER, KNIGHT }

@export var kind: Kind = Kind.ARCHER_TOWER:
	set(value):
		kind = value
		queue_redraw()
# Tower: shoot range. Knight: sword reach around the knight.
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

func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	var color := Color("9fc0dd") if kind == Kind.ARCHER_TOWER else Color("e8a44e")
	draw_circle(Vector2.ZERO, radius, Color(color, 0.07))
	draw_arc(Vector2.ZERO, radius, 0, TAU, 64, Color(color, 0.55), 2, true)
	if kind == Kind.ARCHER_TOWER:
		_draw_tower()
	else:
		_draw_knight()
	var text := ("ARCHER TOWER   r %d   dmg %d   %.2fs" % [roundi(radius), damage, interval]) if kind == Kind.ARCHER_TOWER else ("KNIGHT   reach %d   dmg %d   %d hp" % [roundi(radius), damage, roundi(health)])
	draw_string(ThemeDB.fallback_font, Vector2(-150, 38), text, HORIZONTAL_ALIGNMENT_CENTER, 300, 12, color)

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

func _draw_knight() -> void:
	draw_circle(Vector2.ZERO, 16.0, Color("2f4a6e"))
	draw_circle(Vector2.ZERO, 13.5, Color("aeb7c2"))
	draw_arc(Vector2.ZERO, 11.0, 0, TAU, 24, Color("6d7784"), 2.0, true)
	draw_circle(Vector2(0, -2), 6.0, Color("84909d"))
	draw_line(Vector2(0, -8), Vector2(0, -18), Color("d9c27a"), 2.5, true)
	draw_colored_polygon(PackedVector2Array([Vector2(0, -18), Vector2(10, -13), Vector2(0, -9)]), Color("b8523c"))
	draw_colored_polygon(PackedVector2Array([Vector2(-20, -9), Vector2(-9, -9), Vector2(-10, 7), Vector2(-14.5, 12), Vector2(-19, 7)]), Color("3d5f8a"))
	var hand := Vector2(13, -2)
	draw_line(hand, hand + Vector2(18, -16), Color("e4e8ee"), 3.0, true)
