@tool
extends Node2D

## Decorative map dressing. All gameplay collision and navigation come from
## TerrainRegion polygons; nothing drawn here blocks units.
enum ArtTheme { OUTPOST, BRIAR_PASS, CITADEL }

@export_enum("Outpost", "Briar Pass", "Citadel") var theme: int = ArtTheme.OUTPOST:
	set(value):
		theme = value
		queue_redraw()

var geometry

func set_geometry(value) -> void:
	geometry = value
	queue_redraw()

func _draw() -> void:
	_draw_ground_identity()
	_draw_gate_courtyard()
	match theme:
		ArtTheme.OUTPOST:
			_draw_outpost_details()
		ArtTheme.BRIAR_PASS:
			_draw_briar_details()
		ArtTheme.CITADEL:
			_draw_citadel_details()
	_draw_navigation_outline()

func _draw_ground_identity() -> void:
	match theme:
		ArtTheme.OUTPOST:
			_draw_hill(Vector2(180, 340), 60.0, 28.0, Color("#b3c879", 0.13))
			_draw_hill(Vector2(640, 640), 60.0, 28.0, Color("#c0c77b", 0.10))
			_draw_hill(Vector2(1000, 320), 60.0, 28.0, Color("#6f914f", 0.12))
			_draw_hill(Vector2(1340, 820), 60.0, 28.0, Color("#bdc57b", 0.10))
			_draw_hill(Vector2(1740, 480), 60.0, 28.0, Color("#6f914f", 0.10))
		ArtTheme.BRIAR_PASS:
			_draw_hill(Vector2(180, 340), 60.0, 28.0, Color("#24472f", 0.22))
			_draw_hill(Vector2(600, 580), 60.0, 28.0, Color("#6b8b4b", 0.12))
			_draw_hill(Vector2(1020, 440), 60.0, 28.0, Color("#24472f", 0.18))
			_draw_hill(Vector2(1400, 880), 60.0, 28.0, Color("#6b8b4b", 0.12))
			_draw_hill(Vector2(1860, 560), 60.0, 28.0, Color("#24472f", 0.18))
		ArtTheme.CITADEL:
			_draw_stone_courtyard()
			_draw_courtyard_medallion(Vector2(1100, 700), 30.0)

func _draw_hill(center: Vector2, radius_x: float, radius_y: float, tint: Color) -> void:
	var points := PackedVector2Array()
	for i in range(40):
		var angle := TAU * float(i) / 40.0
		points.append(center + Vector2(cos(angle) * radius_x, sin(angle) * radius_y))
	draw_colored_polygon(points, tint)
	draw_arc(center, radius_x * 0.72, 0.0, TAU, 36, Color(tint.r, tint.g, tint.b, minf(0.30, tint.a + 0.10)), 1.5, true)

func _draw_gate_courtyard() -> void:
	# The court begins beyond the final wall, never painted over its collision.
	var yard := Rect2(2118, 520, 180, 330)
	draw_rect(yard, Color("#a99b7c" if theme == ArtTheme.CITADEL else "#8e9770"))
	draw_rect(yard, Color("#4e4b3f"), false, 4.0)
	for y in range(535, 840, 28):
		draw_line(Vector2(2122, y), Vector2(2296, y), Color(0.25, 0.24, 0.20, 0.25), 1.0)
	for x in range(2135, 2290, 30):
		draw_line(Vector2(x, 524), Vector2(x, 846), Color(0.25, 0.24, 0.20, 0.20), 1.0)
	_draw_gate_buildings()

func _draw_gate_buildings() -> void:
	match theme:
		ArtTheme.OUTPOST:
			_draw_building(Rect2(2215, 545, 64, 62), Color("#6c644d"), Color("#9a704c"))
			_draw_building(Rect2(2215, 757, 64, 62), Color("#665c49"), Color("#846044"))
		ArtTheme.BRIAR_PASS:
			_draw_building(Rect2(2210, 540, 74, 76), Color("#555c49"), Color("#726d50"))
			_draw_building(Rect2(2210, 755, 74, 76), Color("#555c49"), Color("#766b4d"))
			_draw_tree(Vector2(2280, 480), 16.0)
		ArtTheme.CITADEL:
			_draw_building(Rect2(2208, 535, 78, 82), Color("#66665f"), Color("#999486"))
			_draw_building(Rect2(2208, 755, 78, 82), Color("#66665f"), Color("#999486"))

func _draw_building(rect: Rect2, stone: Color, roof: Color) -> void:
	draw_rect(Rect2(rect.position + Vector2(4, 6), rect.size), Color(0.06, 0.07, 0.05, 0.35))
	draw_rect(rect, stone)
	draw_rect(rect.grow(-5), roof)
	draw_rect(Rect2(rect.position + Vector2(rect.size.x * 0.38, rect.size.y * 0.62), Vector2(rect.size.x * 0.24, rect.size.y * 0.32)), Color("#443d32"))
	draw_rect(Rect2(rect.position + Vector2(4, 4), Vector2(rect.size.x - 8, 4)), stone.darkened(0.2))

func _draw_outpost_details() -> void:
	# Ruined-yard scrub and broken paving in the side pockets, away from gate lanes.
	for p in [Vector2(180, 310), Vector2(570, 800), Vector2(930, 550), Vector2(1460, 810), Vector2(1850, 620)]:
		_draw_scrub(p, 13.0)
	_draw_farm_plot(Rect2(130, 430, 110, 62))
	_draw_farm_plot(Rect2(1800, 992, 94, 56))

func _draw_briar_details() -> void:
	# Tree clumps are intentionally placed in open pockets around the root walls.
	for p in [Vector2(430, 260), Vector2(610, 500), Vector2(640, 690), Vector2(1270, 710), Vector2(1700, 780), Vector2(2180, 380)]:
		_draw_tree(p, 18.0 if int(p.x) % 2 == 0 else 22.0)
	for p in [Vector2(880, 490), Vector2(1510, 560), Vector2(1900, 730)]:
		draw_arc(p, 20.0, 0.0, TAU, 24, Color("#82985a", 0.58), 2.0, true)

func _draw_citadel_details() -> void:
	# The tiled kill-court sits between two short gatehouse cheeks.
	var court := Rect2(1785, 600, 130, 160)
	draw_rect(court, Color("#b8b19b", 0.28))
	draw_rect(court, Color("#5b5c53", 0.62), false, 3.0)
	for x in range(1795, 1910, 26):
		draw_line(Vector2(x, 603), Vector2(x, 757), Color(0.25, 0.25, 0.22, 0.22), 1.5)
	for y in range(612, 760, 24):
		draw_line(Vector2(1788, y), Vector2(1912, y), Color(0.25, 0.25, 0.22, 0.22), 1.5)
	for x in [1808, 1852, 1890]:
		draw_rect(Rect2(x, 632, 18, 13), Color("#c6bea5", 0.38))

func _draw_stone_courtyard() -> void:
	var court := Rect2(900, 600, 160, 160)
	draw_rect(court, Color("#b8b19b", 0.16))
	draw_rect(court, Color("#5b5c53", 0.40), false, 2.0)
	for x in range(908, 1060, 24):
		draw_line(Vector2(x, 603), Vector2(x, 757), Color(0.25, 0.25, 0.22, 0.15), 1.0)
	for y in range(612, 760, 24):
		draw_line(Vector2(903, y), Vector2(1057, y), Color(0.25, 0.25, 0.22, 0.15), 1.0)

func _draw_courtyard_medallion(center: Vector2, radius: float) -> void:
	draw_arc(center, radius, 0.0, TAU, 48, Color("#77786e", 0.42), 2.0, true)
	draw_arc(center, radius * 0.68, 0.0, TAU, 48, Color("#77786e", 0.36), 1.0, true)
	for angle in range(0, 360, 45):
		var d := Vector2.RIGHT.rotated(deg_to_rad(float(angle)))
		draw_line(center + d * radius * 0.68, center + d * radius, Color("#77786e", 0.38), 1.5)

func _draw_farm_plot(rect: Rect2) -> void:
	draw_rect(Rect2(rect.position + Vector2(4, 5), rect.size), Color(0.06, 0.08, 0.04, 0.18))
	draw_rect(rect, Color(0.32, 0.36, 0.25, 0.22))
	draw_rect(rect, Color("#77744f"), false, 2.0)
	for y in range(int(rect.position.y + 10), int(rect.end.y - 4), 12):
		draw_line(Vector2(rect.position.x + 7, y), Vector2(rect.end.x - 7, y), Color("#77724d"), 2.0)

func _draw_scrub(center: Vector2, radius: float) -> void:
	draw_circle(center + Vector2(2, 3), radius, Color(0.12, 0.15, 0.08, 0.22))
	draw_circle(center, radius, Color("#65794b"))
	draw_circle(center + Vector2(-4, -3), radius * 0.58, Color("#84975d"))

func _draw_tree(center: Vector2, radius: float) -> void:
	draw_circle(center + Vector2(3, 6), radius * 1.1, Color(0.08, 0.10, 0.06, 0.32))
	draw_circle(center, radius, Color("#435942"))
	draw_circle(center + Vector2(-radius * 0.28, -radius * 0.22), radius * 0.62, Color("#657951"))
	draw_circle(center + Vector2(radius * 0.26, radius * 0.16), radius * 0.43, Color("#536c48"))
	draw_circle(center + Vector2(-radius * 0.12, radius * 0.12), radius * 0.13, Color("#3f4635"))

func _draw_navigation_outline() -> void:
	if geometry == null:
		return
	for segment in geometry.boundary_segments:
		if segment.size() < 2:
			continue
		var a: Vector2 = segment[0]
		var b: Vector2 = segment[1]
		draw_line(a + Vector2(0, 3), b + Vector2(0, 3), Color(0.12, 0.13, 0.10, 0.30), 3.5, true)
		draw_line(a, b, Color("#675f4c"), 1.5, true)
