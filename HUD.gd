extends Control

# HUD logic. Every widget lives in ui/HUD.tscn; this script only wires the
# buttons and pushes game state into the nodes.

const ThemeKit = preload("res://CampTheme.gd")
const Progress = preload("res://Progression.gd")
const Abilities = preload("res://Abilities.gd")
const AbilityBar = preload("res://AbilityBar.gd")

const ACTIVE := 1
const VICTORY := 2
const DEFEAT := 3

signal camp_requested(tab: String)
signal start_requested
signal ability_requested(index: int)
signal pause_requested
signal resume_requested
signal cancel_raid_requested

var progress: Progress
var phase := 0
var gate_hp := 0
var gate_max_hp := 0
var active := 0
var fallen := 0
var earned := 0
var test_mode := false
var fps := 0.0
var sim_ms := 0.0
var reason := ""
var blocked := false
var sapper_count := 0
var paused := false
var victory_pending := false
var royal_favor := 0.0
var royal_favor_max := 100.0
var royal_favor_source := "EARNED FROM KILLS"
var kingdom_summary := ""
var banner_world := Vector2.ZERO
var banner_left := 0.0
var banner_total := 5.0
var banner_radius := 190.0
var warboss_active := false
var warboss_world := Vector2.ZERO
var warboss_hp := 0.0
var warboss_max_hp := 1.0
var warboss_left := 0.0
var warboss_total := 1.0
var warboss_radius := 150.0
var world_mouse_getter: Callable
var target_validator: Callable

var picker_slot := -1

@onready var top_bar: Panel = $TopBar
@onready var bar_title: Label = $TopBar/Row/BarTitle
@onready var status_label: Label = $TopBar/Row/StatusLabel
@onready var scrap_chip: Label = $TopBar/Row/ScrapChip/ScrapLabel
@onready var trophy_chip: Label = $TopBar/Row/TrophyChip/TrophyLabel
@onready var reserve_chip: Label = $TopBar/Row/ReserveChip/ReserveLabel
@onready var campaign_button: Button = $TopBar/Row/CampaignButton
@onready var warband_button: Button = $TopBar/Row/WarbandButton
@onready var arsenal_button: Button = $TopBar/Row/ArsenalButton
@onready var unleash: Button = $TopBar/Row/Unleash
@onready var raid_hud: Control = $RaidHud
@onready var gate_meter: Control = $RaidHud/GateMeter
@onready var gate_label: Label = $RaidHud/GateMeter/GateLabel
@onready var counters_label: Label = $RaidHud/Counters/CountersLabel
@onready var sapper_hint: Label = $RaidHud/SapperHint
@onready var royal_favor_panel: PanelContainer = $RaidHud/RoyalFavorPanel
@onready var royal_favor_label: Label = $RaidHud/RoyalFavorPanel/Column/RoyalFavorLabel
@onready var royal_favor_bar: ProgressBar = $RaidHud/RoyalFavorPanel/Column/RoyalFavorBar
@onready var pause_button: Button = $RaidHud/PauseButton
@onready var pause_overlay: Control = $RaidHud/PauseOverlay
@onready var resume_button: Button = $RaidHud/PauseOverlay/Panel/Column/ResumeButton
@onready var cancel_raid_button: Button = $RaidHud/PauseOverlay/Panel/Column/CancelRaidButton
@onready var result_panel: PanelContainer = $ResultPanel
@onready var result_title: Label = $ResultPanel/Column/ResultTitle
@onready var result_reason: Label = $ResultPanel/Column/ResultReason
@onready var result_kingdom_stats: Label = $ResultPanel/Column/KingdomStats
@onready var ability_bar: AbilityBar = $AbilityBar
@onready var loadout_picker: PanelContainer = $LoadoutPicker
@onready var picker_title: Label = $LoadoutPicker/Column/PickerTitle
@onready var picker_list: VBoxContainer = $LoadoutPicker/Column/PickerList
@onready var spawn_tag: Label = $SpawnTag
@onready var gate_tag: Label = $GateTag

func _ready() -> void:
	bar_title.gui_input.connect(_on_title_input)
	campaign_button.pressed.connect(func(): camp_requested.emit("campaign"))
	warband_button.pressed.connect(func(): camp_requested.emit("warband"))
	arsenal_button.pressed.connect(func(): camp_requested.emit("arsenal"))
	unleash.pressed.connect(func(): start_requested.emit())
	# Cooldown timers must not tick while the raid tree is paused.
	ability_bar.process_mode = Node.PROCESS_MODE_PAUSABLE
	ability_bar.ability_requested.connect(func(index: int): ability_requested.emit(index))
	ability_bar.slot_edit_requested.connect(_open_loadout_picker)
	pause_button.pressed.connect(func(): pause_requested.emit())
	resume_button.pressed.connect(func(): resume_requested.emit())
	cancel_raid_button.pressed.connect(func(): cancel_raid_requested.emit())
	_refresh()

func _on_title_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		camp_requested.emit("campaign")

func setup(new_progress: Progress) -> void:
	progress = new_progress
	_refresh()

func update_display(new_phase: int, hp: int, max_hp: int, new_active: int, new_fallen: int, new_earned: int, testing: bool, new_fps: float, new_sim_ms: float, new_reason: String, is_blocked: bool, new_sapper_count: int = 0) -> void:
	phase = new_phase
	gate_hp = hp
	gate_max_hp = max_hp
	active = new_active
	fallen = new_fallen
	earned = new_earned
	test_mode = testing
	fps = new_fps
	sim_ms = new_sim_ms
	reason = new_reason
	blocked = is_blocked
	sapper_count = maxi(0, new_sapper_count)
	# victory_pending stays true across the victory rush. It is cleared by
	# set_status_pending_victory's counterpart: the result panel only shows
	# when phase actually flips to VICTORY/DEFEAT, so no extra clear needed.
	if phase != ACTIVE:
		victory_pending = false
	_refresh()

## Called by Main the moment the gate HP reaches zero, before the victory rush
## ends. Keeps the status chip in ACTIVE-looking mode but changes the label so
## the player knows the breach is happening, and hides the result panel until
## the rush finishes.
func set_status_pending_victory() -> void:
	victory_pending = true
	if is_node_ready():
		_refresh()

func set_royal_favor(current: float, maximum: float, source_label: String = "EARNED FROM KILLS") -> void:
	royal_favor_max = maxf(1.0, maximum)
	royal_favor = clampf(current, 0.0, royal_favor_max)
	royal_favor_source = source_label
	if is_node_ready():
		royal_favor_label.text = "ROYAL FAVOR  %d / %d   (%s)" % [roundi(royal_favor), roundi(royal_favor_max), royal_favor_source]
		royal_favor_bar.max_value = royal_favor_max
		royal_favor_bar.value = royal_favor

func set_paused(value: bool) -> void:
	paused = value
	if is_node_ready():
		_refresh()

func set_kingdom_raid_summary(summary: String) -> void:
	kingdom_summary = summary
	if is_node_ready():
		result_kingdom_stats.text = kingdom_summary
		result_kingdom_stats.visible = not kingdom_summary.is_empty()

func set_markers(spawn: Vector2, gate: Vector2) -> void:
	spawn_tag.world_pos = spawn
	gate_tag.world_pos = gate

func set_banner(world: Vector2, left: float, radius: float, total: float = 5.0) -> void:
	banner_world = world
	banner_total = maxf(0.1, total)
	banner_left = left
	banner_radius = radius

func set_warboss(active_now: bool, world: Vector2, hp: float, max_hp: float, left: float, total: float, radius: float) -> void:
	warboss_active = active_now
	warboss_world = world
	warboss_hp = hp
	warboss_max_hp = maxf(1.0, max_hp)
	warboss_left = left
	warboss_total = maxf(0.1, total)
	warboss_radius = radius

func trigger_ability(index: int) -> bool:
	if ability_bar == null:
		return false
	return ability_bar.try_activate(index)

func _clear_picker_rows() -> void:
	if picker_list == null:
		return
	for child in picker_list.get_children():
		picker_list.remove_child(child)
		child.queue_free()

func _picker_option(text: String, primary: bool = false, min_height: float = 32.0) -> Button:
	var option := Button.new()
	option.text = text
	option.focus_mode = Control.FOCUS_NONE
	option.theme_type_variation = &"PrimaryButton" if primary else &"CompactButton"
	option.custom_minimum_size = Vector2(0, min_height)
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	option.alignment = HORIZONTAL_ALIGNMENT_LEFT
	picker_list.add_child(option)
	return option

func _open_loadout_picker(slot: int) -> void:
	if progress == null or phase != 0 or test_mode:
		return
	if loadout_picker.visible and picker_slot == slot:
		close_loadout_picker()
		return
	picker_slot = clampi(slot, 0, Progress.LOADOUT_SIZE - 1)
	picker_title.text = "SELECT ABILITY (SLOT %d)" % (picker_slot + 1)
	_clear_picker_rows()
	for id in progress.unlocked_abilities():
		var def: Dictionary = Abilities.get_def(id)
		if def.is_empty():
			continue
		var where := progress.loadout.find(id)
		var mark := " [EQUIPPED]" if where == picker_slot else ""
		var option := _picker_option("%s%s: %s" % [str(def.name), mark, str(def.desc)], where == picker_slot, 32.0)
		option.pressed.connect(_pick_loadout.bind(picker_slot, id))
	var clear_option := _picker_option("None (Empty slot)", false, 28.0)
	clear_option.pressed.connect(_pick_loadout.bind(picker_slot, ""))
	loadout_picker.visible = true
	loadout_picker.reset_size()
	loadout_picker.offset_top = loadout_picker.offset_bottom - loadout_picker.get_combined_minimum_size().y
	loadout_picker.move_to_front()

func close_loadout_picker() -> void:
	if loadout_picker != null:
		loadout_picker.visible = false
	picker_slot = -1

func _pick_loadout(slot: int, id: String) -> void:
	if progress == null:
		return
	if progress.set_loadout_slot(slot, id):
		if ability_bar != null:
			ability_bar.configure(progress.loadout, progress.cooldown_multiplier())
		_refresh()
	close_loadout_picker()

func _unhandled_input(event: InputEvent) -> void:
	if loadout_picker == null or not loadout_picker.visible:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close_loadout_picker()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed:
		close_loadout_picker()

func _unhandled_key_input(event: InputEvent) -> void:
	# HUD stays in PROCESS_MODE_ALWAYS so the pause overlay can resume while
	# the raid tree is frozen. Only handle keys while actually paused.
	if not paused or phase != ACTIVE:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_P, KEY_ESCAPE:
				resume_requested.emit()
				get_viewport().set_input_as_handled()

func _refresh() -> void:
	if not is_node_ready():
		return
	var can_manage: bool = phase != ACTIVE and not test_mode
	if progress != null:
		bar_title.text = "%d. %s" % [progress.level + 1, str(Progress.NAMES[progress.level]).to_upper()]
		if progress.debug_infinite_resources:
			scrap_chip.text = "Scrap ∞"
			trophy_chip.text = "Trophies ∞"
			reserve_chip.text = "Reserve %d" % progress.reserve
		else:
			scrap_chip.text = "Scrap %d" % progress.bank
			trophy_chip.text = "Trophies %d" % progress.trophies
			reserve_chip.text = "Reserve %d" % progress.reserve
		if ability_bar != null:
			ability_bar.configure(progress.loadout, progress.cooldown_multiplier())
	match phase:
		ACTIVE:
			if victory_pending:
				status_label.text = "BREACH!!"
				status_label.add_theme_color_override("font_color", ThemeKit.ACCENT)
			else:
				status_label.text = "ACTIVE"
				status_label.add_theme_color_override("font_color", ThemeKit.SUCCESS)
		VICTORY:
			status_label.text = "VICTORY"
			status_label.add_theme_color_override("font_color", ThemeKit.SUCCESS)
		DEFEAT:
			status_label.text = "DEFEATED"
			status_label.add_theme_color_override("font_color", ThemeKit.DANGER)
		_:
			status_label.text = "TEST" if test_mode else ("BLOCKED" if blocked else "READY")
			status_label.add_theme_color_override("font_color", ThemeKit.TEXT_MUTED if test_mode else ThemeKit.SUCCESS)
	if progress != null and progress.debug_infinite_resources and phase != ACTIVE:
		status_label.text = "DEBUG ∞"
		status_label.add_theme_color_override("font_color", ThemeKit.ACCENT)
	scrap_chip.get_parent().visible = not test_mode
	trophy_chip.get_parent().visible = not test_mode
	reserve_chip.get_parent().visible = not test_mode
	campaign_button.visible = can_manage
	warband_button.visible = can_manage
	arsenal_button.visible = can_manage
	unleash.visible = can_manage
	unleash.text = "WAAAAAAAGH!!! [Space]" if phase == 0 else "TRY 'GAIN! [Space]"
	top_bar.visible = phase != ACTIVE
	raid_hud.visible = phase == ACTIVE
	royal_favor_panel.visible = phase == ACTIVE
	pause_button.visible = phase == ACTIVE
	pause_overlay.visible = phase == ACTIVE and paused
	if phase == ACTIVE:
		gate_meter.ratio = float(gate_hp) / float(maxi(1, gate_max_hp))
		gate_label.text = "GATE: %d / %d" % [gate_hp, gate_max_hp]
		counters_label.text = "GOBBOS STANDIN': %d  |  DEAD 'UNS: %d" % [active, fallen]
		sapper_hint.visible = sapper_count > 0
		sapper_hint.text = "D  DETONATE SAPPERS (%d)" % sapper_count
		royal_favor_label.text = "ROYAL FAVOR  %d / %d   (%s)" % [roundi(royal_favor), roundi(royal_favor_max), royal_favor_source]
		royal_favor_bar.max_value = royal_favor_max
		royal_favor_bar.value = royal_favor
	else:
		sapper_hint.visible = false
	spawn_tag.visible = phase == 0 and not test_mode
	gate_tag.visible = phase == 0 and not test_mode
	if ability_bar != null:
		ability_bar.set_active(phase == ACTIVE and not test_mode)
		ability_bar.set_editable(phase == 0 and not test_mode)
		ability_bar.visible = not test_mode and (phase == ACTIVE or phase == 0)
	if not (phase == 0 and not test_mode):
		close_loadout_picker()
	result_panel.visible = (phase == VICTORY or phase == DEFEAT) and not test_mode
	if result_panel.visible:
		result_title.text = "WE WINZ!!!" if phase == VICTORY else "BACK TO DA CAVE"
		result_reason.text = "%s | SPOILS: %d Scrap" % [reason, earned]
		result_kingdom_stats.text = kingdom_summary
		result_kingdom_stats.visible = not kingdom_summary.is_empty()

func _process(delta: float) -> void:
	if phase != ACTIVE or get_tree().paused:
		return
	if banner_left > 0.0:
		banner_left = maxf(0.0, banner_left - delta)
