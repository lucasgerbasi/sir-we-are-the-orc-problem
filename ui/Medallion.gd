extends Control

# Ornate medallion in the Arsenal detail panel. It shows the branch color and
# the first letter of the selected node.

const Progress = preload("res://Progression.gd")
const ThemeKit = preload("res://CampTheme.gd")

var camp: Control

func _draw() -> void:
	if camp == null or camp.progress == null:
		return
	var id: String = camp.selected
	if not Progress.NODES.has(id):
		return
	var node: Dictionary = Progress.NODES[id]
	var c := size * 0.5
	var r := minf(size.y * 0.5 - 8.0, 34.0)
	var branch := str(node.get("branch", "root"))
	var col: Color = Progress.BRANCH_COLORS.get(branch, ThemeKit.ACCENT)
	draw_circle(c + Vector2(0, 2), r + 4.0, Color(0.03, 0.05, 0.04, 0.55))
	draw_circle(c, r, Color("#1b2230"))
	draw_arc(c, r, 0.0, TAU, 48, col, 2.5, true)
	draw_arc(c, r - 6.0, 0.0, TAU, 48, Color(col, 0.35), 1.0, true)
	for k in range(8):
		var a := TAU * float(k) / 8.0
		draw_circle(c + Vector2.RIGHT.rotated(a) * (r + 6.0), 2.0, Color(col, 0.8))
	var font := ThemeDB.fallback_font
	var initial := str(node.name).substr(0, 1).to_upper()
	draw_string(font, c + Vector2(-r, 8.0), initial, HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, 26, col)
