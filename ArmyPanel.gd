extends Control

const ThemeKit = preload("res://CampTheme.gd")
const Progress = preload("res://Progression.gd")

signal changed
signal tree_requested
signal start_requested
signal travel_requested(level: int)

var progress: Progress
var reserve_label: Label
var balance: Label
var count_label: Label
var runner_label: Label
var shield_label: Label
var standard_label: Label
var count_slider: HSlider
var runner_slider: HSlider
var shield_slider: HSlider
var recruit: Button
var previous: Button
var next: Button
var level_label: Label
var result: Label
var syncing := false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel := PanelContainer.new()
	add_child(panel)
	panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	panel.offset_left = -304
	panel.offset_right = -14
	panel.offset_top = 100
	panel.offset_bottom = -18
	ThemeKit.panel(panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 8)
	scroll.add_child(column)
	column.add_child(ThemeKit.label("ARMY COMPOSITION", 19, ThemeKit.GOLD))
	result = ThemeKit.label("", 13, ThemeKit.MUTED)
	result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(result)
	balance = ThemeKit.label("", 15)
	column.add_child(balance)
	reserve_label = ThemeKit.label("", 14, ThemeKit.MUTED)
	column.add_child(reserve_label)
	recruit = _button(column, "Recruit +5 · 5 Scrap")
	recruit.pressed.connect(_recruit)
	column.add_child(HSeparator.new())
	count_label = ThemeKit.label("", 15)
	column.add_child(count_label)
	count_slider = _slider(column)
	count_slider.value_changed.connect(_count_changed)
	standard_label = ThemeKit.label("", 15, ThemeKit.GREEN)
	column.add_child(standard_label)
	runner_label = ThemeKit.label("", 14)
	column.add_child(runner_label)
	runner_slider = _slider(column)
	runner_slider.step = 0.05
	runner_slider.max_value = 1
	runner_slider.value_changed.connect(_runner_changed)
	shield_label = ThemeKit.label("", 14)
	column.add_child(shield_label)
	shield_slider = _slider(column)
	shield_slider.step = 0.05
	shield_slider.max_value = 1
	shield_slider.value_changed.connect(_shield_changed)
	var tree := _button(column, "Skill tree [T]")
	tree.pressed.connect(func(): tree_requested.emit())
	column.add_child(HSeparator.new())
	level_label = ThemeKit.label("", 14, ThemeKit.MUTED)
	column.add_child(level_label)
	var navigation := HBoxContainer.new()
	column.add_child(navigation)
	previous = _button(navigation, "Previous")
	next = _button(navigation, "Next")
	previous.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	next.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	previous.pressed.connect(func(): travel_requested.emit(progress.level - 1))
	next.pressed.connect(func(): travel_requested.emit(progress.level + 1))
	var unleash := _button(column, "UNLEASH [Space]", true)
	unleash.pressed.connect(func(): start_requested.emit())
	refresh("")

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

func refresh(message: String) -> void:
	if not is_node_ready():
		return
	syncing = true
	result.text = message if not message.is_empty() else "Scan the field and choose your force."
	balance.text = "Scrap   %d" % progress.bank
	reserve_label.text = "Reserve   %d" % progress.reserve
	recruit.text = "Recruit +5 · %d Scrap" % progress.recruit_cost()
	recruit.disabled = progress.bank < progress.recruit_cost() or progress.reserve >= 4000
	var amount: int = progress.selected_count()
	count_label.text = "Deploy   %d / %d" % [amount, progress.reserve]
	count_slider.min_value = 1
	count_slider.max_value = progress.reserve
	count_slider.step = 1
	count_slider.set_value_no_signal(amount)
	var runners := progress.has("runner_breeding")
	var shields := progress.has("shield_breeding")
	runner_label.text = "Runners   %d%%" % roundi(progress.runner_share * 100) if runners else "Runners · locked"
	shield_label.text = "Shields   %d%%" % roundi(progress.shield_share * 100) if shields else "Shields · locked"
	runner_slider.visible = runners
	shield_slider.visible = shields
	runner_slider.set_value_no_signal(progress.runner_share)
	shield_slider.set_value_no_signal(progress.shield_share)
	standard_label.text = "Standard   %d%%" % roundi((1.0 - progress.runner_share - progress.shield_share) * 100)
	level_label.text = "%d / %d   %s" % [progress.level + 1, Progress.MAPS.size(), Progress.NAMES[progress.level]]
	previous.disabled = progress.level == 0
	next.disabled = progress.level >= progress.unlocked_level
	syncing = false

func _notify() -> void:
	progress.save_state()
	changed.emit()

func _recruit() -> void:
	progress.buy_reserve()
	refresh(result.text)
	changed.emit()

func _count_changed(value: float) -> void:
	if syncing:
		return
	progress.deploy_count = -1 if roundi(value) == progress.reserve else roundi(value)
	refresh(result.text)
	_notify()

func _runner_changed(value: float) -> void:
	if syncing:
		return
	progress.runner_share = minf(value, 1.0 - progress.shield_share)
	refresh(result.text)
	_notify()

func _shield_changed(value: float) -> void:
	if syncing:
		return
	progress.shield_share = minf(value, 1.0 - progress.runner_share)
	refresh(result.text)
	_notify()
