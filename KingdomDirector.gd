extends Node

const Units = preload("res://Units.gd")
const HumanUnits = preload("res://HumanUnits.gd")

## Raid-scoped Kingdom economy. Royal Favor is earned only when the Kingdom
## kills Goblins, Tanks, or Sappers. There is no passive income.

signal favor_changed(current: float, maximum: float, source_label: String)
signal raid_economy_finished(summary: Dictionary)
signal dispatch_committed(action_id: String, unit_type: int, amount: int, favor_remaining: float)

const START_FAVOR := 0.0
const MAX_FAVOR := 100.0
const MAX_FIELD_ARMY := 36
const LEVY_DISPATCH_SIZE := 3
const MEN_AT_ARMS_DISPATCH_SIZE := 2
const DISPATCH_RECHECK_INTERVAL := 1.0
const ARROW_RAIN_WINDUP := 2.5
const ARROW_RAIN_FALL_DELAY := 0.28
const ARROW_RAIN_LEAD_SECONDS := ARROW_RAIN_WINDUP + ARROW_RAIN_FALL_DELAY
const ARROW_RAIN_CLUSTER_SCAN_RADIUS := 104.0
const ARROW_RAIN_MIN_TARGETS := 8
const ARROW_RAIN_RADIUS := 96.0
const ARROW_RAIN_DAMAGE := 3.0
const ARROW_RAIN_FAVOR_RESERVE_WINDOW := 4.0
const KILL_REWARDS := {
	Units.GOBLIN: 1.0,
	Units.TANK_ORC: 5.0,
	Units.SAPPER: 2.0,
}

const ACTION_RULES := {
	"dispatch_levies": {"cost": 20.0, "cooldown": 8.0},
	"dispatch_men_at_arms": {"cost": 36.0, "cooldown": 14.0},
	"arrow_rain": {"cost": 30.0, "cooldown": 16.0},
	"flame_trap": {"cost": 24.0, "cooldown": 20.0},
	"barricade": {"cost": 18.0, "cooldown": 12.0},
	"tower_upgrade": {"cost": 40.0, "cooldown": 25.0},
	"tower_repair": {"cost": 20.0, "cooldown": 18.0},
}

var favor := START_FAVOR
var max_favor := MAX_FAVOR
var raid_active := false
var favor_generated := 0.0
var favor_spent := 0.0
var favor_overflow := 0.0
var kills_by_type: Dictionary = {}
var raid_elapsed := 0.0
var action_cooldowns: Dictionary = {}
var dispatch_recheck_timer := 0.0
var troops_dispatched: Dictionary = {}
var dispatches_completed := 0
var actions_used: Dictionary = {}

func start_raid() -> void:
	favor = START_FAVOR
	max_favor = MAX_FAVOR
	favor_generated = 0.0
	favor_spent = 0.0
	favor_overflow = 0.0
	kills_by_type.clear()
	raid_elapsed = 0.0
	action_cooldowns.clear()
	dispatch_recheck_timer = 1.25
	troops_dispatched.clear()
	dispatches_completed = 0
	actions_used.clear()
	raid_active = true
	favor_changed.emit(favor, max_favor, "EARNED FROM KILLS")

func finish_raid() -> Dictionary:
	if not raid_active:
		return {}
	raid_active = false
	var summary := {
		"generated": favor_generated,
		"spent": favor_spent,
		"remaining": favor,
		"overflow": favor_overflow,
		"kills": kills_by_type.duplicate(true),
		"troops_dispatched": troops_dispatched.duplicate(true),
		"dispatches": dispatches_completed,
		"actions_used": actions_used.duplicate(true),
		"elapsed": raid_elapsed,
	}
	action_cooldowns.clear()
	raid_economy_finished.emit(summary)
	return summary

func cancel_raid() -> void:
	raid_active = false
	favor = START_FAVOR
	max_favor = MAX_FAVOR
	favor_generated = 0.0
	favor_spent = 0.0
	favor_overflow = 0.0
	kills_by_type.clear()
	raid_elapsed = 0.0
	action_cooldowns.clear()
	dispatch_recheck_timer = 0.0
	troops_dispatched.clear()
	dispatches_completed = 0
	actions_used.clear()
	favor_changed.emit(favor, max_favor, "EARNED FROM KILLS")

func _process(delta: float) -> void:
	if not raid_active or delta <= 0.0:
		return
	raid_elapsed += delta
	for action_id in action_cooldowns.keys():
		var remaining := maxf(0.0, float(action_cooldowns[action_id]) - delta)
		if remaining <= 0.0001:
			action_cooldowns.erase(action_id)
		else:
			action_cooldowns[action_id] = remaining

## Award favor for a batch of Kingdom-attributed Goblin deaths. The Swarm
## passes a dictionary of unit ID -> kill count so specialist kills pay more.
func award_kills(unit_counts: Dictionary) -> float:
	if not raid_active or unit_counts.is_empty():
		return 0.0
	var earned := 0.0
	for unit_id in unit_counts:
		var count := maxi(0, int(unit_counts[unit_id]))
		if count <= 0:
			continue
		var reward := float(KILL_REWARDS.get(int(unit_id), 0.0))
		if reward <= 0.0:
			continue
		kills_by_type[int(unit_id)] = int(kills_by_type.get(int(unit_id), 0)) + count
		earned += reward * float(count)
	if earned <= 0.0:
		return 0.0
	var accepted := minf(earned, maxf(0.0, max_favor - favor))
	favor = minf(max_favor, favor + earned)
	favor_generated += earned
	favor_overflow += earned - accepted
	favor_changed.emit(favor, max_favor, "EARNED FROM KILLS")
	return accepted

func favor_reward_for(unit_id: int) -> float:
	return float(KILL_REWARDS.get(unit_id, 0.0))

func can_afford(cost: float) -> bool:
	return raid_active and cost >= 0.0 and favor + 0.0001 >= cost

func cooldown_remaining(action_id: String) -> float:
	return maxf(0.0, float(action_cooldowns.get(action_id, 0.0)))

func is_action_ready(action_id: String) -> bool:
	return is_action_ready_with_reserve(action_id, 0.0)

## Like is_action_ready(), but leaves Favor reserved for a higher-priority
## Kingdom spell. Dispatch AI uses this so a good Arrow Rain opportunity is
## not accidentally spent on a troop batch first.
func is_action_ready_with_reserve(action_id: String, favor_reserve: float) -> bool:
	if not raid_active or not ACTION_RULES.has(action_id):
		return false
	if cooldown_remaining(action_id) > 0.0:
		return false
	var rule: Dictionary = ACTION_RULES[action_id]
	var cost := float(rule.get("cost", -1.0))
	return favor - maxf(0.0, favor_reserve) + 0.0001 >= cost

func action_cost(action_id: String) -> float:
	if not ACTION_RULES.has(action_id):
		return -1.0
	return float(ACTION_RULES[action_id].get("cost", -1.0))

func action_cooldown_duration(action_id: String) -> float:
	if not ACTION_RULES.has(action_id):
		return 0.0
	return maxf(0.0, float(ACTION_RULES[action_id].get("cooldown", 0.0)))

func try_use_action(action_id: String) -> bool:
	if not is_action_ready(action_id):
		return false
	var rule: Dictionary = ACTION_RULES[action_id]
	return try_spend(float(rule.get("cost", 0.0)), action_id, float(rule.get("cooldown", 0.0)))

func try_spend(cost: float, cooldown_id: String = "", cooldown_seconds: float = 0.0) -> bool:
	if not can_afford(cost):
		return false
	if not cooldown_id.is_empty() and cooldown_remaining(cooldown_id) > 0.0:
		return false
	favor = maxf(0.0, favor - cost)
	favor_spent += cost
	if not cooldown_id.is_empty() and cooldown_seconds > 0.0:
		action_cooldowns[cooldown_id] = cooldown_seconds
	if not cooldown_id.is_empty():
		actions_used[cooldown_id] = int(actions_used.get(cooldown_id, 0)) + 1
	favor_changed.emit(favor, max_favor, "EARNED FROM KILLS")
	return true

## Decide whether to purchase reinforcements. Called by Main while a raid is
## active. It returns a single proposed dispatch; the caller only confirms the
## purchase after HumanArmy successfully spawns the complete batch.
func evaluate_dispatch(levy_count: int, men_at_arms_count: int, total_count: int, enemy_count: int, delta: float, favor_reserve: float = 0.0) -> Dictionary:
	if not raid_active or enemy_count <= 0 or total_count >= MAX_FIELD_ARMY:
		return {}
	dispatch_recheck_timer = maxf(0.0, dispatch_recheck_timer - maxf(0.0, delta))
	if dispatch_recheck_timer > 0.0:
		return {}
	dispatch_recheck_timer = DISPATCH_RECHECK_INTERVAL
	var free_slots := MAX_FIELD_ARMY - total_count
	# Keep a meaningful shield of cheap troops, then maintain a stronger core.
	var reserve := maxf(0.0, favor_reserve)
	if total_count < 10 and is_action_ready_with_reserve("dispatch_levies", reserve) and free_slots >= LEVY_DISPATCH_SIZE:
		return {"action_id": "dispatch_levies", "unit_type": HumanUnits.LEVY, "amount": LEVY_DISPATCH_SIZE}
	var desired_men_at_arms := clampi(ceili(float(total_count) * 0.34), 2, 10)
	if men_at_arms_count < desired_men_at_arms and is_action_ready_with_reserve("dispatch_men_at_arms", reserve) and free_slots >= MEN_AT_ARMS_DISPATCH_SIZE:
		return {"action_id": "dispatch_men_at_arms", "unit_type": HumanUnits.MEN_AT_ARMS, "amount": MEN_AT_ARMS_DISPATCH_SIZE}
	if is_action_ready_with_reserve("dispatch_levies", reserve) and free_slots >= LEVY_DISPATCH_SIZE:
		return {"action_id": "dispatch_levies", "unit_type": HumanUnits.LEVY, "amount": LEVY_DISPATCH_SIZE}
	if is_action_ready_with_reserve("dispatch_men_at_arms", reserve) and free_slots >= MEN_AT_ARMS_DISPATCH_SIZE:
		return {"action_id": "dispatch_men_at_arms", "unit_type": HumanUnits.MEN_AT_ARMS, "amount": MEN_AT_ARMS_DISPATCH_SIZE}
	return {}

## Record the purchase only after the army confirms the batch appeared on the
## battlefield. This prevents Favor being lost when a blocked spawn is rejected.
func confirm_dispatch(action_id: String, unit_type: int, amount: int) -> bool:
	if amount <= 0 or not try_use_action(action_id):
		return false
	troops_dispatched[unit_type] = int(troops_dispatched.get(unit_type, 0)) + amount
	dispatches_completed += 1
	dispatch_committed.emit(action_id, unit_type, amount, favor)
	return true

func economy_snapshot() -> Dictionary:
	return {
		"favor": favor,
		"maximum": max_favor,
		"generated": favor_generated,
		"spent": favor_spent,
		"overflow": favor_overflow,
		"kills": kills_by_type.duplicate(true),
		"troops_dispatched": troops_dispatched.duplicate(true),
		"dispatches": dispatches_completed,
		"actions_used": actions_used.duplicate(true),
		"elapsed": raid_elapsed,
	}
