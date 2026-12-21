extends Node2D

## Shared, renderer-independent windup/interrupt framework for Kingdom abilities.
## Defenses register casts by stable source key; source stun/destruction cancels them.

signal telegraph_started(telegraph_id: int, source_key: String, target_world: Vector2, radius: float, duration: float, label: String)
signal telegraph_cancelled(telegraph_id: int, source_key: String, target_world: Vector2, radius: float, label: String, reason: String)
signal telegraph_completed(telegraph_id: int, source_key: String, target_world: Vector2, radius: float, label: String)

const MIN_WINDUP := 0.05
const MIN_RADIUS := 12.0
const FEEDBACK_LIFETIME := 1.05
const WARNING_COLOR := Color("#f2b84b")
const INTERRUPT_COLOR := Color("#ff685c")
const COMPLETE_COLOR := Color("#f7e5a3")
const IMPACT_DURATION := 0.48

var raid_active := false
var next_telegraph_id := 1
var active_telegraphs: Dictionary = {}
var feedback: Array[Dictionary] = []
var impact_effects: Array[Dictionary] = []
var animation_time := 0.0

func _ready() -> void:
	z_index = 12
	set_process(true)
	queue_redraw()

## Start a warning owned by a specific defender/source. The returned ID can be
## used to cancel the warning manually; source stun/destruction cancels all of
## that source's active warnings automatically.
func begin_telegraph(source_key: String, target_world: Vector2, windup_seconds: float, radius: float, label: String = "INCOMING", source_world: Vector2 = Vector2.INF, source_label: String = "CASTER") -> int:
	if not raid_active or source_key.strip_edges().is_empty() or windup_seconds < MIN_WINDUP:
		return -1
	var telegraph_id := next_telegraph_id
	next_telegraph_id += 1
	var safe_label := label.strip_edges()
	if safe_label.is_empty():
		safe_label = "INCOMING"
	var duration := maxf(MIN_WINDUP, windup_seconds)
	var safe_radius := maxf(MIN_RADIUS, radius)
	active_telegraphs[telegraph_id] = {
		"id": telegraph_id,
		"source_key": source_key,
		"target_world": target_world,
		"target_local": to_local(target_world),
		"source_local": to_local(source_world) if source_world != Vector2.INF else Vector2.INF,
		"source_label": source_label.strip_edges() if not source_label.strip_edges().is_empty() else "CASTER",
		"radius": safe_radius,
		"duration": duration,
		"remaining": duration,
		"elapsed": 0.0,
		"label": safe_label,
	}
	telegraph_started.emit(telegraph_id, source_key, target_world, safe_radius, duration, safe_label)
	queue_redraw()
	return telegraph_id

func cancel_telegraph(telegraph_id: int, reason: String = "INTERRUPTED") -> bool:
	if not active_telegraphs.has(telegraph_id):
		return false
	var entry: Dictionary = active_telegraphs[telegraph_id]
	active_telegraphs.erase(telegraph_id)
	var target: Vector2 = entry.get("target_local", Vector2.ZERO)
	var label := _feedback_text(reason)
	_add_feedback(target, label)
	_emit_telegraph_cancelled(telegraph_id, entry, reason)
	queue_redraw()
	return true

## Interrupt every active cast belonging to one source. This is called by the
## CPU and GPU Defense scripts when a caster is stunned or destroyed.
func interrupt_source(source_key: String, reason: String = "SOURCE INTERRUPTED") -> int:
	if source_key.is_empty():
		return 0
	var matching_ids: Array[int] = []
	for key in active_telegraphs.keys():
		var entry: Dictionary = active_telegraphs[key]
		if str(entry.get("source_key", "")) == source_key:
			matching_ids.append(int(key))
	var cancelled := 0
	for telegraph_id in matching_ids:
		if cancel_telegraph(telegraph_id, reason):
			cancelled += 1
	return cancelled

func cancel_all(reason: String = "CANCELLED") -> int:
	var ids: Array[int] = []
	for key in active_telegraphs.keys():
		ids.append(int(key))
	var cancelled := 0
	for telegraph_id in ids:
		if cancel_telegraph(telegraph_id, reason):
			cancelled += 1
	return cancelled

func remaining_seconds(telegraph_id: int) -> float:
	if not active_telegraphs.has(telegraph_id):
		return 0.0
	var entry: Dictionary = active_telegraphs[telegraph_id]
	return maxf(0.0, float(entry.get("remaining", 0.0)))

## Visual arrival for Arrow Rain. The gameplay damage is resolved by Main;
## these short streaks are presentation-only and renderer-independent.
func show_arrow_rain_impact(target_world: Vector2, radius: float) -> void:
	var center := to_local(target_world)
	var safe_radius := maxf(MIN_RADIUS, radius)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(absf(center.x * 31.0 + center.y * 17.0)) ^ Time.get_ticks_usec()
	var streaks: Array[Dictionary] = []
	for i in range(28):
		var angle := rng.randf_range(0.0, TAU)
		var distance := sqrt(rng.randf()) * safe_radius * 0.92
		var landing := center + Vector2.from_angle(angle) * distance
		var origin := landing + Vector2(rng.randf_range(-24.0, 24.0), -rng.randf_range(95.0, 185.0))
		streaks.append({"from": origin, "to": landing})
	impact_effects.append({
		"center": center,
		"radius": safe_radius,
		"remaining": IMPACT_DURATION,
		"duration": IMPACT_DURATION,
		"streaks": streaks,
	})
	while impact_effects.size() > 4:
		impact_effects.pop_front()
	queue_redraw()

func start_raid() -> void:
	active_telegraphs.clear()
	feedback.clear()
	impact_effects.clear()
	animation_time = 0.0
	raid_active = true
	queue_redraw()

func stop_raid() -> void:
	raid_active = false
	active_telegraphs.clear()
	feedback.clear()
	impact_effects.clear()
	queue_redraw()

func _process(delta: float) -> void:
	if not raid_active:
		return
	animation_time += maxf(0.0, delta)
	var completed_ids: Array[int] = []
	for key in active_telegraphs.keys():
		var entry: Dictionary = active_telegraphs[key]
		var remaining := maxf(0.0, float(entry.get("remaining", 0.0)) - delta)
		entry["remaining"] = remaining
		entry["elapsed"] = minf(float(entry.get("duration", 0.0)), float(entry.get("elapsed", 0.0)) + delta)
		if remaining <= 0.0001:
			completed_ids.append(int(key))
	for telegraph_id in completed_ids:
		if not active_telegraphs.has(telegraph_id):
			continue
		var entry: Dictionary = active_telegraphs[telegraph_id]
		active_telegraphs.erase(telegraph_id)
		var source_key: String = str(entry.get("source_key", ""))
		var target_world: Vector2 = entry.get("target_world", Vector2.ZERO)
		var radius: float = float(entry.get("radius", MIN_RADIUS))
		var label: String = str(entry.get("label", "INCOMING"))
		telegraph_completed.emit(telegraph_id, source_key, target_world, radius, label)
	var feedback_changed := false
	for i in range(feedback.size() - 1, -1, -1):
		feedback[i]["remaining"] = float(feedback[i].get("remaining", 0.0)) - delta
		if float(feedback[i].get("remaining", 0.0)) <= 0.0:
			feedback.remove_at(i)
		feedback_changed = true
	for i in range(impact_effects.size() - 1, -1, -1):
		impact_effects[i]["remaining"] = float(impact_effects[i].get("remaining", 0.0)) - delta
		if float(impact_effects[i].get("remaining", 0.0)) <= 0.0:
			impact_effects.remove_at(i)
		feedback_changed = true
	if not active_telegraphs.is_empty() or feedback_changed or not completed_ids.is_empty():
		queue_redraw()

func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	var font_size := 16
	for key in active_telegraphs.keys():
		var entry: Dictionary = active_telegraphs[key]
		var target: Vector2 = entry.get("target_local", Vector2.ZERO)
		var radius := maxf(MIN_RADIUS, float(entry.get("radius", MIN_RADIUS)))
		var duration := maxf(MIN_WINDUP, float(entry.get("duration", MIN_WINDUP)))
		var remaining := clampf(float(entry.get("remaining", 0.0)), 0.0, duration)
		var progress := clampf(1.0 - remaining / duration, 0.0, 1.0)
		var pulse := 0.5 + 0.5 * sin(animation_time * 5.0)
		var color := WARNING_COLOR
		color.a = 0.72 + pulse * 0.2
		draw_circle(target, radius, Color(color.r, color.g, color.b, 0.055))
		draw_arc(target, radius, 0.0, TAU, 72, color, 2.4, true)
		draw_arc(target, radius + 7.0, 0.0, TAU, 72, Color(color.r, color.g, color.b, 0.38), 1.2, true)
		if progress > 0.001:
			draw_arc(target, radius + 3.5, -PI * 0.5, -PI * 0.5 + TAU * progress, 72, COMPLETE_COLOR, 3.2, true)
		var cross_size := 10.0 + pulse * 2.0
		draw_line(target + Vector2(-cross_size, 0), target + Vector2(cross_size, 0), color, 1.7, true)
		draw_line(target + Vector2(0, -cross_size), target + Vector2(0, cross_size), color, 1.7, true)
		var title := str(entry.get("label", "INCOMING"))
		draw_string(font, target + Vector2(0, -radius - 13.0), title, HORIZONTAL_ALIGNMENT_CENTER, maxf(120.0, radius * 2.0), font_size, color)
		draw_string(font, target + Vector2(0, 6.0), "%.1f" % remaining, HORIZONTAL_ALIGNMENT_CENTER, 64.0, 18, Color.WHITE)
		var source: Vector2 = entry.get("source_local", Vector2.INF)
		if source != Vector2.INF:
			_draw_caster_marker(font, source, target, str(entry.get("source_label", "CASTER")), pulse)
	for effect in impact_effects:
		var duration := maxf(0.001, float(effect.get("duration", IMPACT_DURATION)))
		var remaining := clampf(float(effect.get("remaining", 0.0)), 0.0, duration)
		var progress := clampf(1.0 - remaining / duration, 0.0, 1.0)
		var alpha := clampf(remaining / duration, 0.0, 1.0)
		var center: Vector2 = effect.get("center", Vector2.ZERO)
		var radius: float = float(effect.get("radius", MIN_RADIUS))
		draw_arc(center, radius, 0.0, TAU, 64, Color(1.0, 0.82, 0.42, alpha * 0.8), 2.2, true)
		for streak in effect.get("streaks", []):
			var from: Vector2 = streak.get("from", center)
			var to: Vector2 = streak.get("to", center)
			var head := from.lerp(to, progress)
			var direction := (to - from).normalized()
			var tail := head - direction * 19.0
			draw_line(tail, head, Color(1.0, 0.94, 0.72, alpha), 2.0, true)
	for item in feedback:
		var target: Vector2 = item.get("target", Vector2.ZERO)
		var remaining := maxf(0.0, float(item.get("remaining", 0.0)))
		var alpha := clampf(remaining / FEEDBACK_LIFETIME, 0.0, 1.0)
		var rise := (1.0 - alpha) * 18.0
		var text := str(item.get("text", "INTERRUPTED"))
		var color := INTERRUPT_COLOR
		color.a = alpha
		draw_line(target + Vector2(-13, -12 - rise), target + Vector2(13, 12 - rise), color, 3.0, true)
		draw_line(target + Vector2(13, -12 - rise), target + Vector2(-13, 12 - rise), color, 3.0, true)
		draw_string(font, target + Vector2(0, -24.0 - rise), text, HORIZONTAL_ALIGNMENT_CENTER, 190.0, font_size, color)


func _draw_caster_marker(font: Font, source: Vector2, target: Vector2, source_label: String, pulse: float) -> void:
	# Dashes connect the target warning to the exact tower responsible for it.
	var tether := target - source
	var tether_length := tether.length()
	if tether_length > 1.0:
		var dash_count := clampi(ceili(tether_length / 34.0), 2, 32)
		for dash_index in range(dash_count):
			var start_t := float(dash_index) / float(dash_count)
			var end_t := minf(1.0, start_t + 0.48 / float(dash_count))
			draw_line(source.lerp(target, start_t), source.lerp(target, end_t), Color(1.0, 0.72, 0.25, 0.58), 2.1, true)
		var travel_t := fposmod(animation_time * 0.78, 1.0)
		var travel_point := source.lerp(target, travel_t)
		draw_circle(travel_point, 4.2 + pulse * 1.1, Color(1.0, 0.9, 0.56, 0.92))
	# A bright double halo sits over the tower sprite, making the caster obvious.
	var halo_radius := 27.0 + pulse * 4.0
	draw_circle(source, 21.0, Color(1.0, 0.66, 0.18, 0.12 + pulse * 0.08))
	draw_arc(source, halo_radius, 0.0, TAU, 56, Color(1.0, 0.78, 0.31, 0.94), 3.0, true)
	draw_arc(source, 18.0, animation_time * 1.3, animation_time * 1.3 + PI * 1.35, 32, Color(1.0, 0.95, 0.7, 0.95), 2.2, true)
	draw_line(source + Vector2(0, -24), source + Vector2(0, -39), Color(1.0, 0.85, 0.46, 0.98), 2.4, true)
	draw_circle(source + Vector2(0, -41), 4.0 + pulse * 1.2, Color(1.0, 0.88, 0.48, 0.98))
	var label_rect := Rect2(source + Vector2(-91, -72), Vector2(182, 22))
	draw_rect(label_rect, Color(0.045, 0.055, 0.05, 0.94))
	draw_rect(label_rect, Color(1.0, 0.76, 0.31, 0.95), false, 1.2, true)
	draw_string(font, source + Vector2(0, -56), "CASTING: " + source_label, HORIZONTAL_ALIGNMENT_CENTER, 178.0, 12, Color(1.0, 0.9, 0.66, 1.0))

func _add_feedback(target: Vector2, text: String) -> void:
	feedback.append({
		"target": target,
		"text": text,
		"remaining": FEEDBACK_LIFETIME,
	})
	while feedback.size() > 12:
		feedback.remove_at(0)

func _feedback_text(reason: String) -> String:
	var normalized := reason.strip_edges().to_upper()
	if normalized.is_empty() or normalized == "SOURCE INTERRUPTED" or normalized == "INTERRUPTED":
		return "CAST INTERRUPTED"
	if normalized == "SOURCE DESTROYED" or normalized == "CASTER DESTROYED":
		return "CASTER DESTROYED"
	return normalized

func _emit_telegraph_cancelled(telegraph_id: int, entry: Dictionary, reason: String) -> void:
	var source_key: String = str(entry.get("source_key", ""))
	var target_world: Vector2 = entry.get("target_world", Vector2.ZERO)
	var radius: float = float(entry.get("radius", MIN_RADIUS))
	var label: String = str(entry.get("label", "INCOMING"))
	telegraph_cancelled.emit(telegraph_id, source_key, target_world, radius, label, reason)
