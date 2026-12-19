extends RefCounted

const INK := Color("#f0e8d3")
const MUTED := Color("#b5b7a2")
const GOLD := Color("#e6ad57")
const GREEN := Color("#8ebc72")
const DARK := Color("#19251d")

static func box(color: Color, border: Color, radius: int = 10, width: int = 1) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(radius)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	return style

static func panel(target: PanelContainer) -> void:
	target.add_theme_stylebox_override("panel", box(DARK, Color("#50634b"), 12, 1))

static func button(target: Button, primary: bool = false) -> void:
	var base := Color("#527442") if primary else Color("#29392c")
	target.add_theme_stylebox_override("normal", box(base, Color("#668357") if primary else Color("#435541"), 7))
	target.add_theme_stylebox_override("hover", box(base.lightened(0.13), GOLD, 7))
	target.add_theme_stylebox_override("pressed", box(base.darkened(0.1), GOLD, 7))
	target.add_theme_stylebox_override("disabled", box(Color("#263027"), Color("#394738"), 7))
	target.add_theme_color_override("font_color", INK)
	target.add_theme_color_override("font_disabled_color", Color("#788372"))

static func label(text: String, size: int, color: Color = INK) -> Label:
	var result := Label.new()
	result.text = text
	result.add_theme_font_size_override("font_size", size)
	result.add_theme_color_override("font_color", color)
	return result
