extends Node2D

enum RaidPhase { READY, ACTIVE, VICTORY, DEFEAT }

const Progress = preload("res://Progression.gd")
const Nav = preload("res://NavigationField.gd")
const SwarmType = preload("res://Swarm.gd")
const HudType = preload("res://HUD.gd")
const GateType = preload("res://Gate.gd")
const DefenseType = preload("res://Defenses.gd")
const ScrapType = preload("res://Scrap.gd")
const BloodType = preload("res://BloodStains.gd")
const CampType = preload("res://WarCamp.gd")
const Entrance = preload("res://CampEntrance.gd")
const ArmyType = preload("res://ArmyPanel.gd")
const CameraType = preload("res://CameraRig.gd")

@export var save_progress := true
@export var start_level := -1

var progress := Progress.new()
var phase := RaidPhase.READY
var gate_hp := 10
var raid_gate_max_hp := 10
var raid_earned := 0
var stress_target := 0
var result_reason := ""
var hud_clock := 0.0
var fps := 0.0
var camp: CampType
var army: ArmyType

@onready var navigation: Nav = $NavigationField
@onready var gate: GateType = $Gate
@onready var blockage: Node2D = $Blockage
@onready var defenses: DefenseType = $Defenses
@onready var swarm: SwarmType = $Swarm
@onready var loot: ScrapType = $Scrap
@onready var hud: HudType = $Interface/HUD
@onready var blood: BloodType = $BloodStains
@onready var camera: CameraType = $CameraRig

func _enter_tree() -> void:
	progress.load_state(save_progress)
	if start_level >= 0:
		progress.level = clampi(start_level, 0, Progress.MAPS.size() - 1)
		progress.unlocked_level = progress.level
	var map := (load(Progress.MAPS[progress.level]) as PackedScene).instantiate()
	map.name = "Map"
	add_child(map)
	move_child(map, 0)

func _ready() -> void:
	RenderingServer.set_default_clear_color(Color("#303c30"))
	var entrance := Entrance.new()
	entrance.position = navigation.spawn_position - Vector2(65, 0)
	$Map.add_child(entrance)
	Engine.physics_ticks_per_second = 30
	Engine.max_physics_steps_per_frame = 2
	swarm.gate_hits.connect(_on_gate_hits)
	swarm.fallen.connect(_on_fallen)
	swarm.exhausted.connect(_on_exhausted)
	defenses.defender_fallen.connect(_on_defender_fallen)
	loot.collected.connect(_on_collected)
	hud.set_markers(navigation.spawn_position, navigation.gate_position)
	gate.position = navigation.gate_position
	gate.set_span(navigation.gate_half_width)
	var posts := get_node_or_null("Map/DefensePosts")
	if posts != null:
		defenses.configure(posts.get_children())
	blockage.visible = navigation.blocked
	camera.setup(navigation.map_size, navigation.spawn_position)
	army = ArmyType.new()
	army.progress = progress
	$Interface.add_child(army)
	army.changed.connect(_refresh_hud)
	army.tree_requested.connect(_open_camp)
	army.start_requested.connect(_start_raid)
	army.travel_requested.connect(_travel)
	camp = CampType.new()
	camp.progress = progress
	camp.visible = false
	$Interface.add_child(camp)
	camp.close_requested.connect(_close_camp)
	camp.changed.connect(_refresh_hud)
	_prepare_raid()

func _selected_reserve() -> int:
	return stress_target if stress_target > 0 else progress.selected_count()

func _prepare_raid() -> void:
	swarm.clear_swarm()
	defenses.stop_raid()
	loot.clear_drops()
	blood.clear_stains()
	raid_gate_max_hp = stress_target if stress_target > 0 else Progress.GATE_HP[progress.level]
	gate_hp = raid_gate_max_hp
	gate.set_health(gate_hp, raid_gate_max_hp)
	raid_earned = 0
	phase = RaidPhase.READY
	result_reason = ""
	_refresh_hud()

func _start_raid() -> void:
	if phase == RaidPhase.ACTIVE or (camp != null and camp.visible):
		return
	_prepare_raid()
	phase = RaidPhase.ACTIVE
	loot.start_raid()
	defenses.start_raid(progress.tower_range_multiplier())
	swarm.start_raid(_selected_reserve(), progress.speed_multiplier(), progress.extra_health(), progress.runner_share, progress.shield_share, progress.gate_bonus(), progress.runner_speed(), progress.runner_health_bonus(), progress.shield_health(), progress.shield_speed())
	camera.start_follow()
	_refresh_hud()

func _finish_raid(won: bool, reason: String) -> void:
	phase = RaidPhase.VICTORY if won else RaidPhase.DEFEAT
	camera.stop_follow()
	camera.show_overview()
	result_reason = reason
	swarm.stop_raid()
	defenses.stop_raid()
	_credit_scrap(loot.collect_all())
	if stress_target == 0:
		var bonus := roundi(raid_earned * (progress.reward_multiplier() - 1.0))
		_credit_scrap(bonus)
		if won:
			progress.record_victory()
		progress.save_state()
	_refresh_hud()

func _on_gate_hits(damage: int, units: int) -> void:
	if phase != RaidPhase.ACTIVE:
		return
	loot.drop_gate(units)
	blood.add_gate(navigation.gate_position, units)
	gate_hp = maxi(0, gate_hp - damage)
	gate.set_health(gate_hp, raid_gate_max_hp)
	if gate_hp == 0:
		_finish_raid(true, "The gate has fallen!")
	else:
		_refresh_hud()

func _on_fallen(points: PackedVector2Array) -> void:
	if phase == RaidPhase.ACTIVE:
		loot.drop_positions(points)
		blood.add_stains(points)

func _on_defender_fallen(points: PackedVector2Array) -> void:
	if phase == RaidPhase.ACTIVE:
		blood.add_stains(points)

func _on_collected(amount: int) -> void:
	if phase == RaidPhase.ACTIVE:
		_credit_scrap(amount)
		_refresh_hud()

func _credit_scrap(amount: int) -> void:
	raid_earned += amount
	if stress_target == 0:
		progress.bank += amount

func _on_exhausted() -> void:
	if phase == RaidPhase.ACTIVE:
		_finish_raid(false, "The gate still stands.")

func _open_camp() -> void:
	if phase == RaidPhase.ACTIVE or stress_target != 0:
		return
	army.hide()
	camp.show()
	camera.controls_enabled = false
	camp.refresh()

func _close_camp() -> void:
	camp.hide()
	army.show()
	camera.controls_enabled = true
	_refresh_hud()

func _travel(level: int) -> void:
	if phase == RaidPhase.ACTIVE or level < 0 or level > progress.unlocked_level:
		return
	progress.select_level(level)
	get_tree().call_deferred("reload_current_scene")

func _toggle_blockage() -> void:
	navigation.set_blocked(not navigation.blocked)
	blockage.visible = navigation.blocked
	if navigation.blocked:
		swarm.relocate_after_blockage()
	_refresh_hud()

func _unhandled_key_input(event: InputEvent) -> void:
	if camp != null and camp.visible:
		return
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_SPACE:
			_start_raid()
		KEY_T:
			_open_camp()
		KEY_U:
			if phase != RaidPhase.ACTIVE and stress_target == 0:
				progress.buy_reserve()
				_refresh_hud()
		KEY_R:
			if phase != RaidPhase.ACTIVE:
				_prepare_raid()
		KEY_F3:
			navigation.set_debug_visible(not navigation.layout.show_flow_arrows)
		KEY_B:
			_toggle_blockage()
		KEY_0, KEY_1, KEY_2, KEY_3:
			if phase != RaidPhase.ACTIVE:
				match event.keycode:
					KEY_0:
						stress_target = 0
					KEY_1:
						stress_target = 240
					KEY_2:
						stress_target = 1000
					KEY_3:
						stress_target = 4000
				_prepare_raid()

func _refresh_hud() -> void:
	if is_instance_valid(army):
		army.visible = phase != RaidPhase.ACTIVE and stress_target == 0 and not (is_instance_valid(camp) and camp.visible)
		army.refresh(result_reason)
	hud.update_display(phase, gate_hp, raid_gate_max_hp, _selected_reserve(), swarm.count, progress.bank, raid_earned, false, stress_target > 0, fps, swarm.sim_ms, result_reason, navigation.blocked)
	hud.set_campaign(progress.level + 1, Progress.NAMES[progress.level])

func _process(delta: float) -> void:
	if phase == RaidPhase.ACTIVE and swarm.count > 0:
		var center := Vector2.ZERO
		var samples := 0
		for i in range(0, swarm.count, maxi(1, int(swarm.count / 32))):
			center += swarm.positions[i]
			samples += 1
		camera.set_follow_target(center / samples)
	hud_clock += delta
	if hud_clock >= 0.25:
		hud_clock = 0.0
		fps = Engine.get_frames_per_second()
		_refresh_hud()
