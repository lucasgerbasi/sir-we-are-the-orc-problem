extends Control

# Game HUD. Shows the campaign card, resource chips, a collapsible army drawer
# and the main raid button. The mutation tree is a separate full screen panel.

const ThemeKit = preload("res://CampTheme.gd")
const Progress = preload("res://Progression.gd")

const ACTIVE := 1
const VICTORY := 2
const DEFEAT := 3

signal tree_requested
signal start_requested
signal travel_requested(level: int)

var progress: Progress
var phase := 0
var gate_hp := 0
var gate_max_hp := 0
var active := 0
var earned := 0
var test_mode := false
var fps := 0.0
var sim_ms := 0.0
var reason := ""
var blocked := false
var drawer_open := false
var syncing := false
var spawn_world := Vector2.ZERO
var gate_world := Vector2.ZERO

var card_title: Label
var status_label: Label
var gate_label: Label
var perf_label: Label
var scrap_chip: Label
var reserve_chip: Label
var army_button: Button
var tree_button: Button
var top_right: HBoxContainer
var unleash: Button
var result_panel: PanelContainer
var result_title: Label
var result_reason: Label
var drawer: PanelContainer
var reserve_label: Label
var recruit: Button
var deploy_label: Label
var deploy_slider: HSlider
var standard_label: Label
var runner_label: Label
var runner_slider: HSlider
var shield_label: Label
var shield_slider: HSlider
var level_label: Label
var prev_button: Button
var next_button: Button

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_card()
	_build_top_right()
	_build_unleash()
	_build_result()
	_build_drawer()
	_build_hint()
	_refresh()

func _button(parent: Node, text: String, primary: bool = false) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	ThemeKit.button(button, primary)
	parent.add_child(button)
	return button

func _slider(parent: Node) -> HSlider:
	var slider := HSlider.new()
	slider.focus_mode = Control.FOCUS_NONE
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(slider)
	return slider

func _chip(parent: Node, text: String, color: Color) -> Label:
	var chip := PanelContainer.new()
	chip.add_theme_stylebox_override("panel", ThemeKit.box(ThemeKit.DARK, Color(color, 0.55), 8, 1))
	parent.add_child(chip)
	var label := ThemeKit.label(text, 15, ThemeKit.INK)
	chip.add_child(label)
	return label

func _build_card() -> void:
	var card := PanelContainer.new()
	add_child(card)
	card.position = Vector2(14, 14)
	card.custom_minimum_size = Vector2(330, 0)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	ThemeKit.panel(card)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 3)
	card.add_child(column)
	var row := HBoxContainer.new()
	column.add_child(row)
	card_title = ThemeKit.label("", 18, ThemeKit.GOLD)
	card_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card_title.clip_text = true
	row.add_child(card_title)
	status_label = ThemeKit.label("READY", 13, ThemeKit.GREEN)
	row.add_child(status_label)
	gate_label = ThemeKit.label("", 14)
	column.add_child(gate_label)
	perf_label = ThemeKit.label("", 11, ThemeKit.MUTED)
	column.add_child(perf_label)

func _build_top_right() -> void:
	top_right = HBoxContainer.new()
	add_child(top_right)
	top_right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	top_right.offset_left = -580
	top_right.offset_right = -14
	top_right.offset_top = 14
	top_right.offset_bottom = 56
	top_right.alignment = BoxContainer.ALIGNMENT_END
	top_right.add_theme_constant_override("separation", 8)
	top_right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scrap_chip = _chip(top_right, "Scrap 0", ThemeKit.GOLD)
	reserve_chip = _chip(top_right, "Reserve 0", Color("9fc0dd"))
	army_button = _button(top_right, "Army", false)
	army_button.custom_minimum_size = Vector2(104, 0)
	army_button.pressed.connect(toggle_army)
	tree_button = _button(top_right, "Mutations  [T]", false)
	tree_button.pressed.connect(func(): tree_requested.emit())

func _build_unleash() -> void:
	unleash = Button.new()
	unleash.text = "UNLEASH RAID   [Space]"
	unleash.focus_mode = Control.FOCUS_NONE
	ThemeKit.button(unleash, true)
	unleash.add_theme_font_size_override("font_size", 19)
	add_child(unleash)
	unleash.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	unleash.offset_left = -165
	unleash.offset_right = 165
	unleash.offset_top = -74
	unleash.offset_bottom = -20
	unleash.pressed.connect(func(): start_requested.emit())

func _build_result() -> void:
	result_panel = PanelContainer.new()
	add_child(result_panel)
	result_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	result_panel.offset_left = -220
	result_panel.offset_right = 220
	result_panel.offset_top = 80
	result_panel.offset_bottom = 152
	result_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemeKit.panel(result_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	result_panel.add_child(column)
	result_title = ThemeKit.label("VICTORY", 18, ThemeKit.GOLD)
	result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(result_title)
	result_reason = ThemeKit.label("", 13, ThemeKit.MUTED)
	result_reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(result_reason)

func _build_drawer() -> void:
	drawer = PanelContainer.new()
	add_child(drawer)
	drawer.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	drawer.offset_left = -318
	drawer.offset_right = -14
	drawer.offset_top = 72
	drawer.offset_bottom = -20
	drawer.mouse_filter = Control.MOUSE_FILTER_STOP
	ThemeKit.panel(drawer)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	drawer.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 8)
	scroll.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var title := ThemeKit.label("ARMY", 18, ThemeKit.GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var hide_button := _button(header, "Hide", false)
	hide_button.add_theme_font_size_override("font_size", 12)
	hide_button.pressed.connect(toggle_army)
	reserve_label = ThemeKit.label("", 14, ThemeKit.MUTED)
	column.add_child(reserve_label)
	recruit = _button(column, "Recruit +5", false)
	recruit.pressed.connect(_recruit)
	column.add_child(HSeparator.new())
	deploy_label = ThemeKit.label("", 15)
	column.add_child(deploy_label)
	deploy_slider = _slider(column)
	deploy_slider.value_changed.connect(_deploy_changed)
	standard_label = ThemeKit.label("", 14, ThemeKit.GREEN)
	standard_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	standard_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(standard_label)
	runner_label = ThemeKit.label("", 14)
	runner_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	runner_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(runner_label)
	runner_slider = _slider(column)
	runner_slider.step = 0.05
	runner_slider.max_value = 1
	runner_slider.value_changed.connect(_runner_changed)
	shield_label = ThemeKit.label("", 14)
	shield_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	shield_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(shield_label)
	shield_slider = _slider(column)
	shield_slider.step = 0.05
	shield_slider.max_value = 1
	shield_slider.value_changed.connect(_shield_changed)
	column.add_child(HSeparator.new())
	column.add_child(ThemeKit.label("CAMPAIGN", 13, ThemeKit.GOLD))
	level_label = ThemeKit.label("", 14, ThemeKit.MUTED)
	column.add_child(level_label)
	var navigation := HBoxContainer.new()
	column.add_child(navigation)
	prev_button = _button(navigation, "◀ Previous", false)
	next_button = _button(navigation, "Next ▶", false)
	prev_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	next_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prev_button.pressed.connect(func(): travel_requested.emit(progress.level - 1))
	next_button.pressed.connect(func(): travel_requested.emit(progress.level + 1))
	var tip := ThemeKit.label("Your reserve is the goblin army for the next raid. Win to unlock the next map.", 12, ThemeKit.MUTED)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(tip)

func _build_hint() -> void:
	var hint := ThemeKit.label("WASD / drag: pan   Wheel: zoom   Tab: overview   F: follow", 12, ThemeKit.MUTED)
	hint.clip_text = true
	add_child(hint)
	hint.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hint.offset_left = 16
	hint.offset_right = 380
	hint.offset_top = -30
	hint.offset_bottom = -10

func setup(new_progress: Progress) -> void:
	progress = new_progress
	_refresh()

func update_display(new_phase: int, hp: int, max_hp: int, new_active: int, new_earned: int, testing: bool, new_fps: float, new_sim_ms: float, new_reason: String, is_blocked: bool) -> void:
	phase = new_phase
	gate_hp = hp
	gate_max_hp = max_hp
	active = new_active
	earned = new_earned
	test_mode = testing
	fps = new_fps
	sim_ms = new_sim_ms
	reason = new_reason
	blocked = is_blocked
	_refresh()

func set_markers(spawn: Vector2, gate: Vector2) -> void:
	spawn_world = spawn
	gate_world = gate

func toggle_army() -> void:
	if phase == ACTIVE or test_mode:
		return
	drawer_open = not drawer_open
	_refresh()

func _refresh() -> void:
	if not is_node_ready():
		return
	var can_manage: bool = phase != ACTIVE and not test_mode
	if progress != null:
		card_title.text = "%d  ·  %s" % [progress.level + 1, Progress.NAMES[progress.level].to_upper()]
		scrap_chip.text = "Scrap  %d" % progress.bank
		reserve_chip.text = "Reserve  %d" % progress.reserve
		prev_button.disabled = progress.level == 0
		next_button.disabled = progress.level >= progress.unlocked_level
		level_label.text = "%d / %d   %s" % [progress.level + 1, Progress.MAPS.size(), Progress.NAMES[progress.level]]
		_refresh_army()
	gate_label.text = "Gate  %d / %d      Field  %d" % [gate_hp, gate_max_hp, active]
	perf_label.text = "%.0f FPS   ·   sim %.1f ms" % [fps, sim_ms]
	match phase:
		ACTIVE:
			status_label.text = "RAID ACTIVE"
			status_label.add_theme_color_override("font_color", ThemeKit.GREEN)
		VICTORY:
			status_label.text = "VICTORY"
			status_label.add_theme_color_override("font_color", ThemeKit.GOLD)
		DEFEAT:
			status_label.text = "DEFEATED"
			status_label.add_theme_color_override("font_color", Color("e07a5f"))
		_:
			status_label.text = "TEST MODE" if test_mode else ("BLOCKED" if blocked else "READY")
			status_label.add_theme_color_override("font_color", ThemeKit.MUTED if test_mode else ThemeKit.GREEN)
	top_right.visible = not test_mode
	army_button.visible = can_manage
	army_button.text = "Army  ▾" if drawer_open else "Army  ▸"
	tree_button.visible = can_manage
	unleash.visible = can_manage
	unleash.text = "UNLEASH RAID   [Space]" if phase == 0 else "RAID AGAIN   [Space]"
	result_panel.visible = (phase == VICTORY or phase == DEFEAT) and not test_mode
	if result_panel.visible:
		result_title.text = "VICTORY" if phase == VICTORY else "RAID ENDED"
		result_reason.text = "%s   +%d Scrap" % [reason, earned]
	if phase == ACTIVE:
		drawer_open = false
	drawer.visible = drawer_open and can_manage
	queue_redraw()

func _refresh_army() -> void:
	if progress == null:
		return
	syncing = true
	reserve_label.text = "Reserve  %d / 4000" % progress.reserve
	var cost: int = progress.recruit_cost()
	recruit.text = "Recruit +5  ·  %d Scrap" % cost
	recruit.disabled = progress.bank < cost or progress.reserve >= 4000
	var amount: int = progress.selected_count()
	deploy_label.text = "Deploy   %d / %d" % [amount, progress.reserve]
	deploy_slider.min_value = 1
	deploy_slider.max_value = progress.reserve
	deploy_slider.step = 1
	deploy_slider.set_value_no_signal(amount)
	var runners: bool = progress.has("runner_breeding")
	var shields: bool = progress.has("shield_breeding")
	runner_label.text = "Runners   %d%%" % roundi(progress.runner_share * 100) if runners else "Runners  ·  unlock Runner Breeding in Mutations"
	shield_label.text = "Shields   %d%%" % roundi(progress.shield_share * 100) if shields else "Shields  ·  unlock Shield Breeding in Mutations"
	runner_slider.visible = runners
	shield_slider.visible = shields
	runner_slider.set_value_no_signal(progress.runner_share)
	shield_slider.set_value_no_signal(progress.shield_share)
	standard_label.text = "Standard goblins   %d%%" % roundi((1.0 - progress.runner_share - progress.shield_share) * 100)
	syncing = false

func _recruit() -> void:
	progress.buy_reserve()
	_refresh()

func _deploy_changed(value: float) -> void:
	if syncing:
		return
	progress.deploy_count = -1 if roundi(value) == progress.reserve else roundi(value)
	progress.save_state()
	_refresh()

func _runner_changed(value: float) -> void:
	if syncing:
		return
	progress.runner_share = minf(value, 1.0 - progress.shield_share)
	progress.save_state()
	_refresh()

func _shield_changed(value: float) -> void:
	if syncing:
		return
	progress.shield_share = minf(value, 1.0 - progress.runner_share)
	progress.save_state()
	_refresh()

func _map_label(world: Vector2, title: String) -> void:
	var p := get_viewport().get_canvas_transform() * world
	var view := get_viewport_rect().size
	if p.x < 55 or p.x > view.x - 340 or p.y < 135 or p.y > view.y - 90:
		return
	var font := ThemeDB.fallback_font
	var width := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 16
	var r := Rect2(p + Vector2(-width * 0.5, -33), Vector2(width, 21))
	draw_rect(r, Color(0.055, 0.085, 0.065, 0.9))
	draw_string(font, r.position + Vector2(0, 15), title, HORIZONTAL_ALIGNMENT_CENTER, width, 13, ThemeKit.GOLD)

func _draw() -> void:
	if phase != 0 or test_mode:
		return
	_map_label(spawn_world, "SPAWN")
	_map_label(gate_world, "GATE")
