extends Node2D

enum RaidPhase { READY, ACTIVE, VICTORY, DEFEAT }

const Progress = preload("res://Progression.gd")
const Abilities = preload("res://Abilities.gd")
const Nav = preload("res://NavigationField.gd")
const SwarmCPUType = preload("res://SwarmCPU.gd")
const DefensesCPUType = preload("res://Defenses.gd")
const HudType = preload("res://HUD.gd")
const GateType = preload("res://Gate.gd")
const ScrapType = preload("res://Scrap.gd")
const BloodType = preload("res://BloodStains.gd")
const CampType = preload("res://WarCamp.gd")
const CameraType = preload("res://CameraRig.gd")
const KingdomDirectorScript = preload("res://KingdomDirector.gd")
const HumanArmyScript = preload("res://HumanArmy.gd")
const HumanUnits = preload("res://HumanUnits.gd")
const TelegraphManagerType = preload("res://TelegraphManager.gd")

const VICTORY_RUSH_DURATION := 3.0
const KINGDOM_SPELL_SCAN_INTERVAL := 0.4
const VICTORY_RUSH_SCRAP_PER_GOBLIN := 0.25

@export var save_progress := true
@export_enum("Auto", "GPU Compute", "CPU MultiMesh") var swarm_backend := 0
@export var start_level := -1

var progress := Progress.new()
var phase := RaidPhase.READY
var gate_hp := 10.0
var raid_gate_max_hp := 10
var raid_earned := 0
var raid_fallen := 0
var raid_elapsed := 0.0
var raid_deployed := 0
var raid_abilities_used := 0
var stress_target := 0
var result_reason := ""
var hud_clock := 0.0
var fps := 0.0
var kingdom
var kingdom_result_summary := ""
var kingdom_status_label := "EARNED FROM KILLS"
var kingdom_status_time := 0.0
var victory_pending := false
var victory_bonus_scrap := 0
var victory_bonus_goblins := 0
var kingdom_spell_scan_timer := 0.0
var kingdom_arrow_rain_plan: Dictionary = {}
var pending_kingdom_impacts: Array[Dictionary] = []

@onready var navigation: Nav = $NavigationField
@onready var gate: GateType = $Gate
@onready var blockage: Node2D = $Blockage
@onready var defenses: Variant = $Defenses
@onready var swarm: Variant = $Swarm
@onready var human_army: HumanArmyScript = $HumanArmy
@onready var loot: ScrapType = $Scrap
@onready var hud: HudType = $Interface/HUD
@onready var camp: CampType = $Interface/WarCamp
@onready var blood: BloodType = $BloodStains
@onready var corpses: Node = $GoblinCorpses
@onready var camera: CameraType = $CameraRig
@onready var entrance: Node2D = $CampEntrance
@onready var telegraphs: TelegraphManagerType = $Telegraphs

func _enter_tree() -> void:
	_configure_swarm_backend()
	progress.load_state(save_progress)
	# Runtime ProjectSettings carry the cheat across campaign scene reloads,
	# without writing the toggle into the player's project or save file.
	if bool(ProjectSettings.get_setting("debug/runtime_infinite_resources", false)):
		progress.set_debug_infinite_resources(true)
	if start_level >= 0:
		progress.level = clampi(start_level, 0, Progress.MAPS.size() - 1)
		progress.unlocked_level = maxi(progress.unlocked_level, progress.level)
	var map := (load(Progress.MAPS[progress.level]) as PackedScene).instantiate()
	map.name = "Map"
	add_child(map)
	move_child(map, 0)


func _configure_swarm_backend() -> void:
	# Godot exposes a RenderingDevice for the Forward+/Mobile renderers.
	# Compatibility and other non-compute configurations use the CPU swarm.
	var rendering_device_available := RenderingServer.get_rendering_device() != null
	var force_cpu := swarm_backend == 2
	var use_cpu := force_cpu or not rendering_device_available
	if use_cpu:
		var swarm_node := get_node_or_null("Swarm")
		var defenses_node := get_node_or_null("Defenses")
		if swarm_node != null:
			swarm_node.set_script(SwarmCPUType)
		if defenses_node != null:
			defenses_node.set_script(DefensesCPUType)
		if not rendering_device_available and swarm_backend == 1:
			push_warning("GPU compute was requested but no RenderingDevice is available; using the CPU MultiMesh swarm.")
		elif not rendering_device_available and swarm_backend == 0:
			print("RenderingDevice unavailable; using CPU MultiMesh swarm fallback.")
	else:
		print("Using GPU compute swarm.")

func _ready() -> void:
	RenderingServer.set_default_clear_color(Color("#10140f"))
	kingdom = KingdomDirectorScript.new()
	kingdom.name = "KingdomDirector"
	add_child(kingdom)
	kingdom.favor_changed.connect(_on_kingdom_favor_changed)
	kingdom.dispatch_committed.connect(_on_kingdom_dispatch_committed)
	swarm.kingdom_units_killed.connect(kingdom.award_kills)
	human_army.configure(navigation, swarm, defenses)
	defenses.set_human_army(human_army)
	defenses.set_telegraph_manager(telegraphs)
	telegraphs.telegraph_cancelled.connect(_on_telegraph_cancelled)
	telegraphs.telegraph_completed.connect(_on_telegraph_completed)
	if corpses != null and corpses.has_method("configure"):
		corpses.call("configure", navigation)
	human_army.fallen.connect(blood.add_stains)
	swarm.human_army = human_army
	entrance.position = navigation.spawn_position - Vector2(65, 0)
	Engine.physics_ticks_per_second = 30
	Engine.max_physics_steps_per_frame = 2
	swarm.gate_hits.connect(_on_gate_hits)
	swarm.fallen.connect(_on_fallen)
	swarm.exhausted.connect(_on_exhausted)
	swarm.warboss_ended.connect(_on_warboss_ended)
	swarm.victory_rush_ended.connect(_on_victory_rush_ended)
	defenses.defender_fallen.connect(_on_defender_fallen)
	defenses.defenders_damaged.connect(_on_defenders_damaged)
	loot.collected.connect(_on_collected)
	hud.setup(progress)
	hud.camp_requested.connect(_open_camp)
	hud.start_requested.connect(_start_raid)
	hud.ability_requested.connect(_on_ability_requested)
	hud.pause_requested.connect(_pause_raid)
	hud.resume_requested.connect(_resume_raid)
	hud.cancel_raid_requested.connect(_cancel_raid)
	hud.set_markers(navigation.spawn_position, navigation.gate_position)
	hud.world_mouse_getter = func() -> Vector2: return get_global_mouse_position()
	hud.target_validator = _validate_ability_target
	gate.position = navigation.gate_position
	gate.set_span(navigation.gate_half_width)
	var posts := get_node_or_null("Map/DefensePosts")
	if posts != null:
		defenses.configure(posts.get_children())
	blockage.visible = navigation.blocked
	camera.setup(navigation.map_size, navigation.spawn_position)
	camp.progress = progress
	camp.visible = false
	camp.close_requested.connect(_close_camp)
	camp.changed.connect(_refresh_hud)
	camp.deploy_requested.connect(_travel)
	_prepare_raid()

func _selected_unit_count() -> int:
	return stress_target if stress_target > 0 else progress.selected_unit_count()

func _prepare_raid() -> void:
	telegraphs.stop_raid()
	swarm.clear_swarm()
	human_army.clear_army()
	defenses.stop_raid()
	loot.clear_drops()
	blood.clear_stains()
	if corpses != null and corpses.has_method("clear_corpses"):
		corpses.call("clear_corpses")
	raid_gate_max_hp = stress_target if stress_target > 0 else Progress.GATE_HP[progress.level]
	gate_hp = float(raid_gate_max_hp)
	gate.set_health(gate_hp, float(raid_gate_max_hp))
	raid_earned = 0
	raid_fallen = 0
	raid_elapsed = 0.0
	raid_deployed = _selected_unit_count()
	raid_abilities_used = 0
	phase = RaidPhase.READY
	result_reason = ""
	kingdom_result_summary = ""
	kingdom_status_label = "EARNED FROM KILLS"
	kingdom_status_time = 0.0
	kingdom_spell_scan_timer = 0.0
	kingdom_arrow_rain_plan.clear()
	pending_kingdom_impacts.clear()
	victory_pending = false
	victory_bonus_scrap = 0
	victory_bonus_goblins = 0
	if hud != null:
		hud.set_kingdom_raid_summary(kingdom_result_summary)
	_refresh_hud()

func _start_raid() -> void:
	if phase == RaidPhase.ACTIVE or (camp != null and camp.visible):
		return
	if get_tree().paused:
		get_tree().paused = false
	if hud != null:
		hud.set_paused(false)
	_prepare_raid()
	raid_deployed = _selected_unit_count()
	phase = RaidPhase.ACTIVE
	kingdom.start_raid()
	telegraphs.start_raid()
	loot.start_raid()
	defenses.start_raid(1.0)
	var composition: Dictionary = {}
	if stress_target <= 0:
		composition = progress.selected_composition()
	swarm.start_raid(raid_deployed, 1.0, 0, 0, composition)
	human_army.start_raid(navigation.gate_position, defenses.barrack_spawn_points_world())
	camera.start_follow()
	_refresh_hud()

func _finish_raid(won: bool, reason: String) -> void:
	if get_tree().paused:
		get_tree().paused = false
	if hud != null:
		hud.set_paused(false)
	var kingdom_stats: Dictionary = kingdom.finish_raid() if kingdom != null else {}
	human_army.stop_raid()
	if not kingdom_stats.is_empty():
		var dispatch_total := 0
		for dispatched_count in kingdom_stats.get("troops_dispatched", {}).values():
			dispatch_total += int(dispatched_count)
		var arrow_rains := int(kingdom_stats.get("actions_used", {}).get("arrow_rain", 0))
		kingdom_result_summary = "ROYAL FAVOR: +%d from kills  ·  %d spent  ·  %d remaining  ·  %d reinforcements  ·  %d Arrow Rains" % [roundi(float(kingdom_stats.get("generated", 0.0))), roundi(float(kingdom_stats.get("spent", 0.0))), roundi(float(kingdom_stats.get("remaining", 0.0))), dispatch_total, arrow_rains]
	phase = RaidPhase.VICTORY if won else RaidPhase.DEFEAT
	pending_kingdom_impacts.clear()
	telegraphs.stop_raid()
	camera.stop_follow()
	camera.show_overview()
	result_reason = reason
	if victory_bonus_goblins > 0:
		result_reason += "   ·   +%d Breach Bonus Scrap (%d goblins made it in)" % [victory_bonus_scrap, victory_bonus_goblins]
	victory_pending = false
	swarm.stop_raid()
	defenses.stop_raid()
	_credit_scrap(loot.collect_all())
	if stress_target == 0:
		var bonus := roundi(raid_earned * (progress.reward_multiplier() - 1.0))
		_credit_scrap(bonus)
		if won:
			var victory_scrap := progress.victory_scrap_bonus()
			if victory_scrap > 0:
				_credit_scrap(victory_scrap)
			var extra_reserve := progress.victory_reserve_bonus()
			if extra_reserve > 0:
				progress.reserve = mini(Progress.MAX_RESERVE, progress.reserve + extra_reserve)
			var stats := {"time": raid_elapsed, "deployed": raid_deployed, "fallen": raid_fallen, "abilities_used": raid_abilities_used}
			var reward := progress.record_victory(progress.level, stats)
			var trophy_gain := int(reward.get("trophies", 0))
			if trophy_gain > 0:
				result_reason += "   ·   +%d Trophies" % trophy_gain
			var new_medals: Array = reward.get("medals", [])
			if not new_medals.is_empty():
				var names := PackedStringArray()
				for medal in new_medals:
					names.append(str(medal))
				result_reason += "   ·   Medal: %s" % ", ".join(names)
		progress.save_state()
	_refresh_hud()

func _on_telegraph_cancelled(_telegraph_id: int, _source_key: String, _target_world: Vector2, _radius: float, _label: String, _reason: String) -> void:
	if phase != RaidPhase.ACTIVE:
		return
	kingdom_status_label = "CAST INTERRUPTED"
	kingdom_status_time = 1.8
	if is_instance_valid(hud):
		hud.set_royal_favor(kingdom.favor, kingdom.max_favor, kingdom_status_label)

func _on_telegraph_completed(_telegraph_id: int, _source_key: String, target_world: Vector2, radius: float, label: String) -> void:
	if phase != RaidPhase.ACTIVE or label != "ARROW RAIN":
		return
	telegraphs.show_arrow_rain_impact(target_world, radius)
	pending_kingdom_impacts.append({
		"target_world": target_world,
		"radius": radius,
		"remaining": KingdomDirectorScript.ARROW_RAIN_FALL_DELAY,
	})
	kingdom_status_label = "ARROWS INCOMING"
	kingdom_status_time = 0.75
	if is_instance_valid(hud):
		hud.set_royal_favor(kingdom.favor, kingdom.max_favor, kingdom_status_label)

func _resolve_arrow_rain(target_world: Vector2, radius: float) -> void:
	if phase != RaidPhase.ACTIVE:
		return
	var target_local: Vector2 = swarm.to_local(target_world)
	var affected: int = swarm.apply_kingdom_area_damage(target_local, radius, KingdomDirectorScript.ARROW_RAIN_DAMAGE)
	kingdom_status_label = "ARROW RAIN: %d IN AREA" % affected
	kingdom_status_time = 2.2
	if is_instance_valid(hud):
		hud.set_royal_favor(kingdom.favor, kingdom.max_favor, kingdom_status_label)

func _process_pending_kingdom_impacts(delta: float) -> void:
	for i in range(pending_kingdom_impacts.size() - 1, -1, -1):
		var impact: Dictionary = pending_kingdom_impacts[i]
		impact["remaining"] = float(impact.get("remaining", 0.0)) - delta
		if float(impact.get("remaining", 0.0)) > 0.0:
			continue
		pending_kingdom_impacts.remove_at(i)
		var target_world: Vector2 = impact.get("target_world", Vector2.ZERO)
		var radius: float = float(impact.get("radius", KingdomDirectorScript.ARROW_RAIN_RADIUS))
		_resolve_arrow_rain(target_world, radius)

## The Kingdom aims at the densest predicted Goblin cluster, not its current
## position. Both swarm backends implement the same prediction/damage methods.
## Favor is reserved only while a valid tower and a worthwhile cluster exist.
func _evaluate_kingdom_arrow_rain(delta: float) -> float:
	kingdom_spell_scan_timer = maxf(0.0, kingdom_spell_scan_timer - maxf(0.0, delta))
	if kingdom_spell_scan_timer <= 0.0:
		kingdom_spell_scan_timer = KINGDOM_SPELL_SCAN_INTERVAL
		kingdom_arrow_rain_plan.clear()
		if phase == RaidPhase.ACTIVE and swarm.count >= KingdomDirectorScript.ARROW_RAIN_MIN_TARGETS:
			var prediction: Dictionary = swarm.predict_dense_cluster(
				KingdomDirectorScript.ARROW_RAIN_LEAD_SECONDS,
				KingdomDirectorScript.ARROW_RAIN_CLUSTER_SCAN_RADIUS
			)
			if not prediction.is_empty() and int(prediction.get("count", 0)) >= KingdomDirectorScript.ARROW_RAIN_MIN_TARGETS:
				var target_local: Vector2 = prediction.get("position", Vector2.INF)
				if target_local != Vector2.INF:
					var target_world: Vector2 = swarm.to_global(target_local)
					var caster: Dictionary = defenses.nearest_tower_source(target_world)
					if not caster.is_empty():
						kingdom_arrow_rain_plan = {
							"target_world": target_world,
							"source_key": str(caster.get("source_key", "")),
							"cluster_count": int(prediction.get("count", 0)),
						}
	if kingdom_arrow_rain_plan.is_empty():
		return 0.0
	if kingdom.is_action_ready("arrow_rain"):
		# Refresh the prediction at cast time so the full windup + fall delay is
		# still ahead of the target when the telegraph actually begins.
		var fresh_prediction: Dictionary = swarm.predict_dense_cluster(
			KingdomDirectorScript.ARROW_RAIN_LEAD_SECONDS,
			KingdomDirectorScript.ARROW_RAIN_CLUSTER_SCAN_RADIUS
		)
		if fresh_prediction.is_empty() or int(fresh_prediction.get("count", 0)) < KingdomDirectorScript.ARROW_RAIN_MIN_TARGETS:
			kingdom_arrow_rain_plan.clear()
			return 0.0
		var target_local: Vector2 = fresh_prediction.get("position", Vector2.INF)
		if target_local == Vector2.INF:
			kingdom_arrow_rain_plan.clear()
			return 0.0
		var target_world: Vector2 = swarm.to_global(target_local)
		var current_caster: Dictionary = defenses.nearest_tower_source(target_world)
		if current_caster.is_empty():
			kingdom_arrow_rain_plan.clear()
			return 0.0
		var source_key := str(current_caster.get("source_key", ""))
		var source_world: Vector2 = current_caster.get("world_position", Vector2.INF)
		var source_label := str(current_caster.get("display_name", "ARCHER TOWER"))
		var telegraph_id := telegraphs.begin_telegraph(
			source_key,
			target_world,
			KingdomDirectorScript.ARROW_RAIN_WINDUP,
			KingdomDirectorScript.ARROW_RAIN_RADIUS,
			"ARROW RAIN",
			source_world,
			source_label
		)
		if telegraph_id >= 0:
			if kingdom.try_use_action("arrow_rain"):
				kingdom_status_label = "CASTING: %s" % source_label
				kingdom_status_time = KingdomDirectorScript.ARROW_RAIN_WINDUP + 0.5
				if is_instance_valid(hud):
					hud.set_royal_favor(kingdom.favor, kingdom.max_favor, kingdom_status_label)
				kingdom_arrow_rain_plan.clear()
				return 0.0
			telegraphs.cancel_telegraph(telegraph_id, "NOT FUNDED")
	# Hold the spell's cost when it will become available soon, instead of
	# buying a troop batch that drains the treasury just before a good cast.
	if kingdom.cooldown_remaining("arrow_rain") <= KingdomDirectorScript.ARROW_RAIN_FAVOR_RESERVE_WINDOW:
		return kingdom.action_cost("arrow_rain")
	return 0.0

func _on_kingdom_favor_changed(current: float, maximum: float, source_label: String) -> void:
	kingdom_status_label = source_label
	kingdom_status_time = 0.0
	if is_instance_valid(hud):
		hud.set_royal_favor(current, maximum, source_label)

func _on_kingdom_dispatch_committed(action_id: String, unit_type: int, amount: int, _favor_remaining: float) -> void:
	var troop_name := "LEVIES" if unit_type == HumanUnits.LEVY else "MEN-AT-ARMS"
	kingdom_status_label = "DISPATCHED %d %s" % [amount, troop_name]
	kingdom_status_time = 2.5
	if is_instance_valid(hud):
		hud.set_royal_favor(kingdom.favor, kingdom.max_favor, kingdom_status_label)

func _attempt_kingdom_dispatch(plan: Dictionary) -> void:
	var action_id := str(plan.get("action_id", ""))
	var unit_type := int(plan.get("unit_type", -1))
	var amount := int(plan.get("amount", 0))
	if amount <= 0 or not kingdom.is_action_ready(action_id):
		return
	var spawned := human_army.dispatch_troops(unit_type, amount, navigation.gate_position)
	if spawned != amount:
		return
	if not kingdom.confirm_dispatch(action_id, unit_type, spawned):
		human_army.rollback_last_dispatch(spawned)

func _on_gate_hits(damage: float, units: int) -> void:
	if phase != RaidPhase.ACTIVE:
		return
	loot.drop_gate(maxi(1, ceili(damage)))
	blood.add_gate(navigation.gate_position, units)
	gate_hp = maxf(0.0, gate_hp - damage)
	gate.set_health(gate_hp, float(raid_gate_max_hp))
	if gate_hp <= 0.0 and not victory_pending:
		# The gate is down, but the horde is still pouring through the breach.
		# Trigger a short victory rush so goblins do not freeze mid-stride, and
		# award extra scrap proportional to how many make it in. The result
		# panel is deferred until the rush ends.
		victory_pending = true
		result_reason = "SMASHED DA GATE!!"
		swarm.start_victory_rush(VICTORY_RUSH_DURATION)
		if hud != null:
			hud.set_status_pending_victory()
	else:
		_refresh_hud()

func _on_victory_rush_ended(bonus_count: int) -> void:
	if not victory_pending or phase != RaidPhase.ACTIVE:
		return
	victory_bonus_goblins = bonus_count
	victory_bonus_scrap = ceili(float(bonus_count) * VICTORY_RUSH_SCRAP_PER_GOBLIN)
	# Credit the breach bonus before _finish_raid flushes raid_earned into bank
	# and applies the reward multiplier, so it benefits from Scavengers etc.
	_credit_scrap(victory_bonus_scrap)
	_finish_raid(true, result_reason)

func _on_fallen(points: PackedVector2Array) -> void:
	if phase == RaidPhase.ACTIVE:
		raid_fallen += points.size()
		loot.drop_positions(points)
		blood.add_stains(points)
		if corpses != null and corpses.has_method("add_corpses"):
			var world_points := PackedVector2Array()
			for point in points:
				world_points.append(swarm.to_global(point))
			corpses.call("add_corpses", world_points)

func _on_defender_fallen(points: PackedVector2Array) -> void:
	if phase == RaidPhase.ACTIVE:
		blood.add_stains(points)

func _on_defenders_damaged(amount: float, where: Vector2) -> void:
	if phase == RaidPhase.ACTIVE:
		loot.drop_burst(where, ceili(amount * 0.5 * progress.defender_scrap_multiplier()))

func _on_warboss_ended(fell: bool) -> void:
	if fell and phase == RaidPhase.ACTIVE:
		blood.add_stains(PackedVector2Array([swarm.warboss_pos]))
	_refresh_hud()

func _on_ability_requested(_index: int) -> void:
	if phase != RaidPhase.ACTIVE:
		return

func _validate_ability_target(id: String, world_pos: Vector2) -> String:
	if id == Abilities.WARBOSS and swarm.count_in_radius(world_pos, Abilities.WARBOSS_RADIUS) == 0:
		return "Warboss must be summoned near your goblins!"
	return ""

func _cast_ability(index: int, point: Vector2) -> bool:
	if phase != RaidPhase.ACTIVE or hud == null or hud.ability_bar == null:
		return false
	var bar := hud.ability_bar
	if not bar.can_cast(index):
		return false
	var id: String = bar.slots[index]
	var def: Dictionary = Abilities.get_def(id)
	if def.is_empty():
		return false
	var target := point.clamp(Vector2(8, 8), Vector2(navigation.map_size) - Vector2(8, 8))
	if id == Abilities.WARBOSS:
		if not navigation.geometry.safe(target, 10.0):
			target = navigation.relocate(target)
	elif id != Abilities.ROCK_LOBBER:
		if not navigation._safe(target, 6.0):
			target = navigation.relocate(target)
	if not _validate_ability_target(id, target).is_empty():
		return false
	match id:
		Abilities.BANNER:
			swarm.place_banner(target, float(def.duration) + progress.banner_duration_bonus(), Abilities.BANNER_RADIUS * progress.banner_radius_multiplier())
		Abilities.ROCK_LOBBER:
			defenses.rock_impact(target, Abilities.ROCK_RADIUS, Abilities.ROCK_DAMAGE, Abilities.ROCK_STUN)
		Abilities.WARBOSS:
			swarm.summon_warboss(target, float(def.duration) + progress.warboss_duration_bonus(), Abilities.WARBOSS_RADIUS)
		Abilities.CALL_HORDE:
			swarm.reinforce(Abilities.CALL_HORDE_AMOUNT + progress.call_horde_bonus(), target)
		_:
			return false
	bar.cast(index)
	raid_abilities_used += 1
	_refresh_hud()
	return true

func _pause_raid() -> void:
	if phase != RaidPhase.ACTIVE or get_tree().paused:
		return
	if hud.ability_bar != null:
		hud.ability_bar.cancel()
	get_tree().paused = true
	if hud != null:
		hud.set_paused(true)

func _resume_raid() -> void:
	if phase != RaidPhase.ACTIVE or not get_tree().paused:
		return
	get_tree().paused = false
	if hud != null:
		hud.set_paused(false)

func _toggle_pause() -> void:
	if phase != RaidPhase.ACTIVE:
		return
	if get_tree().paused:
		_resume_raid()
	else:
		_pause_raid()

func _cancel_raid() -> void:
	if phase != RaidPhase.ACTIVE:
		return
	get_tree().paused = false
	if hud != null:
		hud.set_paused(false)
		if hud.ability_bar != null:
			hud.ability_bar.cancel()
	if kingdom != null:
		kingdom.cancel_raid()
	kingdom_status_label = "EARNED FROM KILLS"
	kingdom_status_time = 0.0
	camera.stop_follow()
	camera.show_overview()
	_prepare_raid()

func _unhandled_input(event: InputEvent) -> void:
	if phase != RaidPhase.ACTIVE or hud == null or hud.ability_bar == null:
		return
	if hud.ability_bar.armed < 0:
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			var local_ev := make_input_local(event) as InputEventMouseButton
			_cast_ability(hud.ability_bar.armed, local_ev.position)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			hud.ability_bar.cancel()
			get_viewport().set_input_as_handled()

func _on_collected(amount: int) -> void:
	if phase == RaidPhase.ACTIVE:
		_credit_scrap(amount)
		_refresh_hud()

func _credit_scrap(amount: int) -> void:
	raid_earned += amount
	if stress_target == 0 and not progress.debug_infinite_resources:
		progress.bank += amount

func _on_exhausted() -> void:
	if phase == RaidPhase.ACTIVE and not victory_pending:
		_finish_raid(false, "The gate still stands.")

func _open_camp(tab: String = "campaign") -> void:
	if phase == RaidPhase.ACTIVE or stress_target != 0:
		return
	hud.close_loadout_picker()
	hud.visible = false
	camp.show()
	camp.set_tab(tab)
	camera.controls_enabled = false
	camp.refresh()

func _close_camp() -> void:
	camp.hide()
	hud.visible = true
	camera.controls_enabled = true
	_refresh_hud()

func _travel(level: int) -> void:
	if phase == RaidPhase.ACTIVE or level < 0 or level > progress.unlocked_level:
		return
	progress.select_level(level)
	if camp != null:
		camp.hide()
	get_tree().call_deferred("reload_current_scene")

func _toggle_blockage() -> void:
	navigation.set_blocked(not navigation.blocked)
	blockage.visible = navigation.blocked
	if navigation.blocked:
		swarm.relocate_after_blockage()
	human_army.rebuild_flow_field()
	_refresh_hud()

func _toggle_debug_infinite_resources() -> void:
	progress.set_debug_infinite_resources(not progress.debug_infinite_resources)
	ProjectSettings.set_setting("debug/runtime_infinite_resources", progress.debug_infinite_resources)
	print("[DEBUG] Infinite resources: %s" % ("ON" if progress.debug_infinite_resources else "OFF"))
	if camp != null and camp.visible:
		camp.refresh()
	_refresh_hud()

func _debug_unlock_everything() -> void:
	progress.unlock_everything()
	print("[DEBUG] All progression, abilities, specialists and campaign maps unlocked.")
	if camp != null and camp.visible:
		camp.refresh()
	_refresh_hud()

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	# Developer cheats are available from the campaign hub and during raids.
	match event.keycode:
		KEY_F6:
			_toggle_debug_infinite_resources()
			get_viewport().set_input_as_handled()
			return
		KEY_F7:
			_debug_unlock_everything()
			get_viewport().set_input_as_handled()
			return
	if camp != null and camp.visible:
		if event is InputEventKey and event.pressed and not event.echo:
			match event.keycode:
				KEY_ESCAPE:
					_close_camp()
				KEY_L:
					camp.set_tab("campaign")
				KEY_C:
					camp.set_tab("warband")
				KEY_T:
					camp.set_tab("arsenal")
		return
	if phase == RaidPhase.ACTIVE:
		match event.keycode:
			KEY_P:
				_toggle_pause()
				get_viewport().set_input_as_handled()
			KEY_D:
				swarm.detonate_sappers()
			KEY_1:
				hud.trigger_ability(0)
			KEY_2:
				hud.trigger_ability(1)
			KEY_3:
				hud.trigger_ability(2)
			KEY_ESCAPE:
				if hud.ability_bar != null and hud.ability_bar.armed >= 0:
					hud.ability_bar.cancel()
				else:
					_pause_raid()
				get_viewport().set_input_as_handled()
		return
	if event.shift_pressed:
		match event.keycode:
			KEY_0:
				stress_target = 0
				_prepare_raid()
			KEY_1:
				stress_target = 240
				_prepare_raid()
			KEY_2:
				stress_target = 1000
				_prepare_raid()
			KEY_3:
				stress_target = 4000
				_prepare_raid()
			KEY_4:
				stress_target = 10000
				_prepare_raid()
			KEY_5:
				stress_target = 50000
				_prepare_raid()
		return
	match event.keycode:
		KEY_SPACE:
			_start_raid()
		KEY_L:
			_open_camp("campaign")
		KEY_C:
			_open_camp("warband")
		KEY_T:
			_open_camp("arsenal")
		KEY_1:
			if phase == RaidPhase.READY and stress_target == 0:
				hud.trigger_ability(0)
		KEY_2:
			if phase == RaidPhase.READY and stress_target == 0:
				hud.trigger_ability(1)
		KEY_3:
			if phase == RaidPhase.READY and stress_target == 0:
				hud.trigger_ability(2)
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

func _refresh_hud() -> void:
	if is_instance_valid(hud):
		hud.update_display(phase, roundi(gate_hp), raid_gate_max_hp, swarm.count, raid_fallen, raid_earned, stress_target > 0, fps, swarm.sim_ms, result_reason, navigation.blocked, swarm.sapper_count)
		hud.set_royal_favor(kingdom.favor, kingdom.max_favor, kingdom_status_label)
		hud.set_kingdom_raid_summary(kingdom_result_summary)
		hud.set_banner(swarm.banner_pos, swarm.banner_time, swarm.banner_radius, swarm.banner_duration)
		hud.set_warboss(swarm.warboss_active, swarm.warboss_pos, swarm.warboss_hp, swarm.warboss_max_hp, swarm.warboss_time, swarm.warboss_duration, swarm.warboss_radius)

func _process(delta: float) -> void:
	if phase == RaidPhase.ACTIVE:
		_process_pending_kingdom_impacts(delta)
		raid_elapsed += delta
		if kingdom_status_time > 0.0:
			kingdom_status_time = maxf(0.0, kingdom_status_time - delta)
			if kingdom_status_time <= 0.0:
				kingdom_status_label = "EARNED FROM KILLS"
		var favor_reserve := _evaluate_kingdom_arrow_rain(delta)
		var dispatch_plan: Dictionary = kingdom.evaluate_dispatch(
			human_army.count_unit_type(HumanUnits.LEVY),
			human_army.count_unit_type(HumanUnits.MEN_AT_ARMS),
			human_army.active_count(),
			swarm.count,
			delta,
			favor_reserve
		)
		if not dispatch_plan.is_empty():
			_attempt_kingdom_dispatch(dispatch_plan)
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
