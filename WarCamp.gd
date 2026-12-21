extends Control

# War Camp logic. Layout lives in ui/WarCamp.tscn; the map cards and the
# upgrade tree are their own scene/script nodes.

const Progress = preload("res://Progression.gd")
const Units = preload("res://Units.gd")
const MapCardScene = preload("res://ui/MapCard.tscn")

const TAB_ORDER := ["campaign", "warband", "arsenal"]

signal close_requested
signal changed
signal deploy_requested(level: int)

var progress: Progress
var tab := "campaign"
var selected := "muster"
var syncing := false

@onready var tab_buttons: Dictionary = {
	"campaign": $Tabs/CampaignTab,
	"warband": $Tabs/WarbandTab,
	"arsenal": $Tabs/ArsenalTab,
}
@onready var close_button: Button = $Tabs/CloseButton
@onready var campaign_scroll: ScrollContainer = $CampaignScroll
@onready var campaign_list: VBoxContainer = $CampaignScroll/CampaignList
@onready var warband_scroll: ScrollContainer = $WarbandScroll
@onready var reserve_label: Label = $WarbandScroll/Card/Column/ReserveLabel
@onready var recruit: Button = $WarbandScroll/Card/Column/Recruit
@onready var deploy_label: Label = $WarbandScroll/Card/Column/DeployLabel
@onready var composition_label: Label = $WarbandScroll/Card/Column/CompositionLabel
@onready var deploy_slider: HSlider = $WarbandScroll/Card/Column/DeploySlider
@onready var tank_orc_label: Label = $WarbandScroll/Card/Column/TankOrcRow/TankOrcLabel
@onready var tank_orc_slider: HSlider = $WarbandScroll/Card/Column/TankOrcRow/TankOrcSlider
@onready var tank_orc_minus: Button = $WarbandScroll/Card/Column/TankOrcRow/TankOrcMinus
@onready var tank_orc_count: Label = $WarbandScroll/Card/Column/TankOrcRow/TankOrcCount
@onready var tank_orc_plus: Button = $WarbandScroll/Card/Column/TankOrcRow/TankOrcPlus
@onready var sapper_label: Label = $WarbandScroll/Card/Column/SapperRow/SapperLabel
@onready var sapper_slider: HSlider = $WarbandScroll/Card/Column/SapperRow/SapperSlider
@onready var sapper_minus: Button = $WarbandScroll/Card/Column/SapperRow/SapperMinus
@onready var sapper_count: Label = $WarbandScroll/Card/Column/SapperRow/SapperCount
@onready var sapper_plus: Button = $WarbandScroll/Card/Column/SapperRow/SapperPlus
@onready var goblin_archer_label: Label = $WarbandScroll/Card/Column/GoblinArcherRow/GoblinArcherLabel
@onready var goblin_archer_slider: HSlider = $WarbandScroll/Card/Column/GoblinArcherRow/GoblinArcherSlider
@onready var goblin_archer_minus: Button = $WarbandScroll/Card/Column/GoblinArcherRow/GoblinArcherMinus
@onready var goblin_archer_count: Label = $WarbandScroll/Card/Column/GoblinArcherRow/GoblinArcherCount
@onready var goblin_archer_plus: Button = $WarbandScroll/Card/Column/GoblinArcherRow/GoblinArcherPlus
@onready var arsenal_panel: PanelContainer = $ArsenalPanel
@onready var detail_kind: Label = $ArsenalPanel/Column/DetailKind
@onready var detail_title: Label = $ArsenalPanel/Column/DetailTitle
@onready var detail_medallion: Control = $ArsenalPanel/Column/DetailMedallion
@onready var detail_body: Label = $ArsenalPanel/Column/DetailBody
@onready var detail_status: Label = $ArsenalPanel/Column/DetailStatus
@onready var buy: Button = $ArsenalPanel/Column/Buy
@onready var refund: Button = $ArsenalPanel/Column/Refund
@onready var tree: Control = $ArsenalTree

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	close_button.pressed.connect(func(): close_requested.emit())
	tab_buttons["campaign"].pressed.connect(set_tab.bind("campaign"))
	tab_buttons["warband"].pressed.connect(set_tab.bind("warband"))
	tab_buttons["arsenal"].pressed.connect(set_tab.bind("arsenal"))
	recruit.pressed.connect(_recruit)
	deploy_slider.value_changed.connect(_deploy_changed)
	tank_orc_slider.value_changed.connect(_tank_orc_slider_changed)
	tank_orc_minus.pressed.connect(_adjust_tank_orc_cap.bind(-1))
	tank_orc_plus.pressed.connect(_adjust_tank_orc_cap.bind(1))
	sapper_slider.value_changed.connect(_sapper_slider_changed)
	sapper_minus.pressed.connect(_adjust_sapper_cap.bind(-1))
	sapper_plus.pressed.connect(_adjust_sapper_cap.bind(1))
	goblin_archer_slider.value_changed.connect(_goblin_archer_slider_changed)
	goblin_archer_minus.pressed.connect(_adjust_goblin_archer_cap.bind(-1))
	goblin_archer_plus.pressed.connect(_adjust_goblin_archer_cap.bind(1))
	buy.pressed.connect(_buy)
	refund.pressed.connect(_refund)
	detail_medallion.camp = self
	_sync_tab_ui()
	refresh()

func set_tab(value: String) -> void:
	if not TAB_ORDER.has(value):
		value = "campaign"
	tab = value
	_sync_tab_ui()
	refresh()

func _sync_tab_ui() -> void:
	for id in tab_buttons:
		(tab_buttons[id] as Button).button_pressed = id == tab
	campaign_scroll.visible = tab == "campaign"
	warband_scroll.visible = tab == "warband"
	arsenal_panel.visible = tab == "arsenal"
	tree.visible = tab == "arsenal"

func refresh() -> void:
	if not is_node_ready() or progress == null:
		return
	_sync_tab_ui()
	_refresh_campaign()
	_refresh_warband()
	_refresh_arsenal()
	tree.queue_redraw()
	detail_medallion.queue_redraw()

func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()

func _refresh_campaign() -> void:
	if campaign_list == null:
		return
	_clear_children(campaign_list)
	for i in range(Progress.MAPS.size()):
		var card := MapCardScene.instantiate()
		campaign_list.add_child(card)
		card.setup(i, progress)
		card.deploy_requested.connect(_on_deploy)

func _on_deploy(level: int) -> void:
	deploy_requested.emit(level)

func _refresh_warband() -> void:
	if progress == null or reserve_label == null:
		return
	syncing = true
	reserve_label.text = "Warband Reserve: %d points / %d%s" % [progress.reserve, Progress.MAX_RESERVE, "  ·  DEBUG" if progress.debug_infinite_resources else ""]
	var cost: int = progress.recruit_cost()
	recruit.text = "Reserve Full (DEBUG)" if progress.debug_infinite_resources and progress.reserve >= Progress.MAX_RESERVE else "Buy +%d Reserve (%d Scrap)" % [progress.recruit_amount(), cost]
	recruit.disabled = progress.bank < cost or progress.reserve >= Progress.MAX_RESERVE
	var budget := progress.selected_budget()
	deploy_label.text = "Raid budget: %d / %d Reserve" % [budget, progress.reserve]
	deploy_slider.min_value = 1
	deploy_slider.max_value = progress.reserve
	deploy_slider.step = 1
	deploy_slider.set_value_no_signal(budget)
	var tank_unlocked := progress.has("tank_orc")
	var sapper_unlocked := progress.has("sapper")
	var archer_unlocked := progress.has("goblin_archer")
	var tank_count := progress.selected_tank_orc_count(budget)
	var sapper_amount := progress.selected_sapper_count(budget)
	var archer_amount := progress.selected_goblin_archer_count(budget)
	var goblin_count := progress.selected_goblin_count(budget)
	var army_count := goblin_count + tank_count + sapper_amount + archer_amount
	composition_label.text = "Army: %d Goblins + %d Tanks + %d Sappers + %d Archers = %d units" % [goblin_count, tank_count, sapper_amount, archer_amount, army_count]
	tank_orc_label.text = "Tank Orcs (%d Reserve each) · %d in raid" % [Units.reserve_cost(Units.TANK_ORC), tank_count] if tank_unlocked else "Tank Orcs: Locked (2 Trophies in Arsenal)"
	# The selector shows the saved preferred cap, not the budget-clipped count.
	# Actual deployable counts are shown in the row text and composition summary.
	tank_orc_count.text = "%d/%d" % [progress.tank_orc_cap, Progress.MAX_TANK_ORC_CAP] if tank_unlocked else "-"
	tank_orc_slider.max_value = Progress.MAX_TANK_ORC_CAP
	tank_orc_slider.set_value_no_signal(progress.tank_orc_cap if tank_unlocked else 0)
	tank_orc_slider.editable = tank_unlocked
	tank_orc_minus.disabled = not tank_unlocked or progress.tank_orc_cap <= 0
	tank_orc_plus.disabled = not tank_unlocked or progress.tank_orc_cap >= Progress.MAX_TANK_ORC_CAP
	sapper_label.text = "Sappers (%d Reserve each) · %d in raid" % [Units.reserve_cost(Units.SAPPER), sapper_amount] if sapper_unlocked else "Sappers: Locked (2 Trophies in Arsenal)"
	sapper_count.text = "%d/%d" % [progress.sapper_cap, Progress.MAX_SAPPER_CAP] if sapper_unlocked else "-"
	sapper_slider.max_value = Progress.MAX_SAPPER_CAP
	sapper_slider.set_value_no_signal(progress.sapper_cap if sapper_unlocked else 0)
	sapper_slider.editable = sapper_unlocked
	sapper_minus.disabled = not sapper_unlocked or progress.sapper_cap <= 0
	sapper_plus.disabled = not sapper_unlocked or progress.sapper_cap >= Progress.MAX_SAPPER_CAP
	goblin_archer_label.text = "Goblin Archers (%d Reserve each) · %d in raid" % [Units.reserve_cost(Units.GOBLIN_ARCHER), archer_amount] if archer_unlocked else "Goblin Archers: Locked (2 Trophies in Arsenal)"
	goblin_archer_count.text = "%d/%d" % [progress.goblin_archer_cap, Progress.MAX_GOBLIN_ARCHER_CAP] if archer_unlocked else "-"
	goblin_archer_slider.max_value = Progress.MAX_GOBLIN_ARCHER_CAP
	goblin_archer_slider.set_value_no_signal(progress.goblin_archer_cap if archer_unlocked else 0)
	goblin_archer_slider.editable = archer_unlocked
	goblin_archer_minus.disabled = not archer_unlocked or progress.goblin_archer_cap <= 0
	goblin_archer_plus.disabled = not archer_unlocked or progress.goblin_archer_cap >= Progress.MAX_GOBLIN_ARCHER_CAP
	syncing = false

func _set_tank_orc_cap(value: int) -> void:
	if progress == null or syncing:
		return
	if progress.set_tank_orc_cap(clampi(value, 0, Progress.MAX_TANK_ORC_CAP)):
		refresh()
		changed.emit()

func _set_sapper_cap(value: int) -> void:
	if progress == null or syncing:
		return
	if progress.set_sapper_cap(clampi(value, 0, Progress.MAX_SAPPER_CAP)):
		refresh()
		changed.emit()

func _set_goblin_archer_cap(value: int) -> void:
	if progress == null or syncing:
		return
	if progress.set_goblin_archer_cap(clampi(value, 0, Progress.MAX_GOBLIN_ARCHER_CAP)):
		refresh()
		changed.emit()

func _tank_orc_slider_changed(value: float) -> void:
	_set_tank_orc_cap(roundi(value))

func _sapper_slider_changed(value: float) -> void:
	_set_sapper_cap(roundi(value))

func _goblin_archer_slider_changed(value: float) -> void:
	_set_goblin_archer_cap(roundi(value))

func _adjust_tank_orc_cap(amount: int) -> void:
	if progress == null:
		return
	_set_tank_orc_cap(progress.tank_orc_cap + amount)

func _adjust_sapper_cap(amount: int) -> void:
	if progress == null:
		return
	_set_sapper_cap(progress.sapper_cap + amount)

func _adjust_goblin_archer_cap(amount: int) -> void:
	if progress == null:
		return
	_set_goblin_archer_cap(progress.goblin_archer_cap + amount)

func _recruit() -> void:
	if progress.buy_reserve():
		refresh()
		changed.emit()

func _deploy_changed(value: float) -> void:
	if syncing or progress == null:
		return
	progress.set_deploy_budget(roundi(value))
	refresh()
	changed.emit()

func _refresh_arsenal() -> void:
	if progress == null or buy == null:
		return
	if not Progress.NODES.has(selected):
		selected = "muster"
	var node: Dictionary = Progress.NODES[selected]
	var rank := progress.node_rank(selected)
	var maximum := int(node.max)
	var currency := progress.node_currency(selected)
	var currency_name := "Trophies" if currency == "trophy" else "Scrap"
	detail_kind.text = "%s NODE (%s)" % [str(node.kind).to_upper(), currency_name.to_upper()]
	detail_title.text = str(node.name)
	detail_body.text = str(node.desc)
	var requirement: String = node.requires
	if rank >= maximum:
		detail_status.text = "Rank: %d / %d (Maxed)" % [rank, maximum]
		buy.text = "Maxed"
	elif not requirement.is_empty() and not progress.has(requirement):
		detail_status.text = "Requires: %s" % str(Progress.NODES[requirement].name)
		buy.text = "Locked"
	else:
		detail_status.text = "Rank: %d / %d | Next: %d %s" % [rank, maximum, progress.node_cost(selected), currency_name]
		buy.text = "Upgrade (FREE - DEBUG)" if progress.debug_infinite_resources else "Upgrade (%d %s)" % [progress.node_cost(selected), currency_name]
	buy.disabled = not progress.can_buy_node(selected)
	refund.disabled = progress.ranks.is_empty()

func _buy() -> void:
	if progress == null:
		return
	if progress.buy_node(selected):
		refresh()
		changed.emit()

func _refund() -> void:
	progress.respec()
	refresh()
	changed.emit()
