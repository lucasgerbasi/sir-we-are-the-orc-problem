extends Node2D

# Human defenders: archer towers shoot arrows at goblins in range, knights
# stand on the path, block movement while alive, fight nearby goblins and can
# be killed by the swarm.

const Nav = preload("res://NavigationField.gd")
const SwarmType = preload("res://Swarm.gd")
const Marker = preload("res://DefenseMarker.gd")

const TOWER_KIND := 0
const KNIGHT_KIND := 1
const ARROW_SPEED := 560.0
const ARROW_LIFE := 1.6
const ARROW_HIT_RADIUS := 10.0
const ARROW_TRACK_RADIUS := 34.0
const KNIGHT_BLOCK_RADIUS := 16.0
const KNIGHT_CONTACT_RADIUS := 56.0
const KNIGHT_ENGAGE_RADIUS := 120.0
const CONTACT_INTERVAL := 0.6
const CONTACT_MAX_HITS := 2
const KNIGHT_SWING_ARC := 1.1
const KNIGHT_MAX_TARGETS := 3

signal defender_fallen(points: PackedVector2Array)

@onready var navigation: Nav = $"../NavigationField"
@onready var swarm: SwarmType = $"../Swarm"

var towers: Array[Dictionary] = []
var knights: Array[Dictionary] = []
var arrows: Array[Dictionary] = []
var running := false
var range_multiplier := 1.0
var tower_kills := 0
var knight_kills := 0
var tower_shots := 0

func configure(markers: Array) -> void:
	towers.clear()
	knights.clear()
	arrows.clear()
	for marker in markers:
		if marker.kind == Marker.Kind.KNIGHT:
			knights.append({
				"pos": navigation.relocate(to_local(marker.global_position)),
				"reach": marker.radius,
				"interval": maxf(0.2, marker.interval),
				"delay": marker.start_delay,
				"damage": maxi(1, marker.damage),
				"aim": Vector2.RIGHT,
				"health_max": marker.health,
				"health": marker.health,
				"alive": true,
				"time": 0.0,
				"contact": 0.0,
				"swing": 0.0,
				"flash": 0.0,
			})
		else:
			towers.append({
				"pos": to_local(marker.global_position),
				"radius": marker.radius,
				"interval": maxf(0.2, marker.interval),
				"delay": marker.start_delay,
				"damage": maxi(1, marker.damage),
				"time": 0.0,
				"shots": 0,
				"recoil": 0.0,
				"aim": Vector2.RIGHT,
			})
	queue_redraw()

func start_raid(range_scale: float = 1.0) -> void:
	range_multiplier = range_scale
	running = true
	tower_kills = 0
	knight_kills = 0
	tower_shots = 0
	arrows.clear()
	for tower in towers:
		tower.time = 0.0
		tower.recoil = 0.0
	for knight in knights:
		knight.alive = true
		knight.health = knight.health_max
		knight.time = 0.0
		knight.contact = 0.0
		knight.swing = 0.0
		knight.flash = 0.0
		knight.aim = Vector2.RIGHT
		navigation.add_blocker(to_global(knight.pos), KNIGHT_BLOCK_RADIUS, KNIGHT_ENGAGE_RADIUS)
	queue_redraw()

func stop_raid() -> void:
	running = false
	arrows.clear()
	navigation.clear_blockers()
	for knight in knights:
		knight.alive = true
		knight.health = knight.health_max
		knight.swing = 0.0
		knight.flash = 0.0
	queue_redraw()

func _physics_process(delta: float) -> void:
	for tower in towers:
		tower.recoil = maxf(0.0, float(tower.recoil) - delta)
	for knight in knights:
		knight.swing = maxf(0.0, float(knight.swing) - delta)
		knight.flash = maxf(0.0, float(knight.flash) - delta)
	if not running:
		return
	_update_towers(delta)
	_update_arrows(delta)
	_update_knights(delta)

func _update_towers(delta: float) -> void:
	for tower in towers:
		tower.time = float(tower.time) + delta
		var elapsed: float = float(tower.time) - float(tower.delay)
		if elapsed < float(tower.interval):
			continue
		tower.time = float(tower.delay) + fmod(elapsed, float(tower.interval))
		var origin := to_global(tower.pos)
		var target := swarm.nearest_in_radius(origin, float(tower.radius) * range_multiplier)
		if target == Vector2.INF:
			continue
		tower.aim = (target - origin).normalized()
		tower.recoil = 0.16
		tower.shots = int(tower.shots) + 1
		tower_shots += 1
		arrows.append({
			"pos": origin + Vector2(tower.aim) * 16.0,
			"target": target,
			"life": ARROW_LIFE,
			"damage": int(tower.damage),
		})

func _update_arrows(delta: float) -> void:
	var i := 0
	while i < arrows.size():
		var arrow: Dictionary = arrows[i]
		var pos: Vector2 = arrow.pos
		var target: Vector2 = arrow.target
		arrow.life = float(arrow.life) - delta
		# Follow the goblin the arrow was aimed at. If it died, track another
		# goblin near the old spot.
		var tracked := swarm.nearest_in_radius(target, ARROW_TRACK_RADIUS)
		if tracked != Vector2.INF:
			target = tracked
			arrow.target = target
		var step := pos.distance_to(target)
		if step <= ARROW_HIT_RADIUS or step <= ARROW_SPEED * delta:
			swarm.damage_area(target, ARROW_HIT_RADIUS, int(arrow.damage))
			tower_kills += swarm.last_deaths
			arrows.remove_at(i)
			continue
		if float(arrow.life) <= 0.0:
			arrows.remove_at(i)
			continue
		arrow.pos = pos.move_toward(target, ARROW_SPEED * delta)
		i += 1

func _update_knights(delta: float) -> void:
	for knight in knights:
		if not knight.alive:
			continue
		var center := to_global(knight.pos)
		# Face the nearest goblin so the sword swings toward it.
		var facing := swarm.nearest_in_radius(center, maxf(float(knight.reach), KNIGHT_CONTACT_RADIUS))
		if facing != Vector2.INF:
			var to_goblin: Vector2 = facing - center
			if to_goblin.length_squared() > 0.01:
				knight.aim = to_goblin.normalized()
		knight.time = float(knight.time) + delta
		var elapsed: float = float(knight.time) - float(knight.delay)
		if elapsed >= float(knight.interval):
			knight.time = float(knight.delay) + fmod(elapsed, float(knight.interval))
			var aim: Vector2 = knight.aim
			if swarm.damage_arc(center, aim, float(knight.reach), KNIGHT_SWING_ARC, int(knight.damage), KNIGHT_MAX_TARGETS) > 0:
				knight.swing = 0.28
				knight_kills += swarm.last_deaths
		knight.contact = float(knight.contact) + delta
		if float(knight.contact) >= CONTACT_INTERVAL:
			knight.contact = float(knight.contact) - CONTACT_INTERVAL
			var attackers := mini(swarm.count_in_radius(center, KNIGHT_CONTACT_RADIUS), CONTACT_MAX_HITS)
			if attackers > 0:
				knight.health = maxf(0.0, float(knight.health) - float(attackers))
				knight.flash = 0.2
				if float(knight.health) <= 0.0:
					knight.alive = false
					navigation.remove_blocker(center)
					defender_fallen.emit(PackedVector2Array([center]))
					continue
	queue_redraw()

func _process(_delta: float) -> void:
	queue_redraw()

func _draw() -> void:
	for tower in towers:
		if running:
			var reach: float = float(tower.radius) * range_multiplier
			draw_circle(tower.pos, reach, Color(0.62, 0.75, 0.87, 0.045))
			draw_arc(tower.pos, reach, 0, TAU, 64, Color(0.62, 0.75, 0.87, 0.22), 1.5, true)
		_draw_tower(tower)
	for arrow in arrows:
		var pos: Vector2 = arrow.pos
		var target: Vector2 = arrow.target
		var direction := (target - pos).normalized() if target.distance_squared_to(pos) > 0.01 else Vector2.RIGHT
		draw_line(pos - direction * 15.0, pos, Color("f6e7b8"), 2.0, true)
		draw_line(pos - direction * 15.0, pos - direction * 19.0 - direction.orthogonal() * 3.0, Color("d8c58e"), 1.5, true)
		draw_line(pos - direction * 15.0, pos - direction * 19.0 + direction.orthogonal() * 3.0, Color("d8c58e"), 1.5, true)
	for knight in knights:
		_draw_knight(knight)

func _draw_tower(tower: Dictionary) -> void:
	var p: Vector2 = tower.pos
	var aim: Vector2 = tower.aim
	var kick: float = float(tower.recoil) / 0.16
	draw_circle(p + Vector2(3, 5), 19.0, Color(0.08, 0.1, 0.12, 0.35))
	# Stone base with battlements.
	draw_rect(Rect2(p + Vector2(-17, -17), Vector2(34, 34)), Color("4e5258"))
	draw_rect(Rect2(p + Vector2(-14, -14), Vector2(28, 28)), Color("9a9b93"))
	for corner in [Vector2(-17, -17), Vector2(9, -17), Vector2(-17, 9), Vector2(9, 9)]:
		draw_rect(Rect2(p + corner, Vector2(8, 8)), Color("c2c1b4"))
	# Wooden platform and archer.
	draw_circle(p, 12.5, Color("5c4630"))
	draw_circle(p, 10.0, Color("8a6a45"))
	draw_circle(p + Vector2(-1.5, -1.5), 5.0, Color("31507a"))
	draw_circle(p + Vector2(-1.5, -1.5), 3.0, Color("e6c49a"))
	# Bow arm pointing at the target.
	var bow := p + aim * (15.0 - 4.0 * kick)
	draw_line(p, bow, Color("2b2f36"), 3.0, true)
	draw_arc(bow + aim * 4.0, 8.0, aim.angle() - 1.25, aim.angle() + 1.25, 10, Color("d8c58e"), 2.0, true)
	draw_line(bow + aim.rotated(-1.25) * 8.0, bow + aim.rotated(1.25) * 8.0, Color("f6e7b8", 0.7), 1.0, true)
	# Roof flag.
	draw_line(p + Vector2(0, -18), p + Vector2(0, -30), Color("2b2f36"), 2.0, true)
	draw_colored_polygon(PackedVector2Array([p + Vector2(0, -30), p + Vector2(11, -26.5), p + Vector2(0, -23)]), Color("8fb3d6"))
	if kick > 0.0:
		draw_circle(p + aim * 20.0, 3.0 + 4.0 * kick, Color(1.0, 0.86, 0.5, 0.55 * kick))

func _draw_knight(knight: Dictionary) -> void:
	var p: Vector2 = knight.pos
	if not knight.alive:
		# Fallen knight: helmet and shield on the ground.
		draw_circle(p + Vector2(2, 3), 13.0, Color(0.25, 0.22, 0.2, 0.45))
		draw_circle(p + Vector2(-5, 2), 7.0, Color("7b828c"))
		draw_rect(Rect2(p + Vector2(4, -6), Vector2(12, 15)), Color("33465e"))
		draw_line(p + Vector2(-12, 9), p + Vector2(14, -8), Color("93999f"), 3.0, true)
		return
	var hurt: float = float(knight.flash) / 0.2
	var swing: float = float(knight.swing) / 0.28
	var aim: Vector2 = knight.aim
	var aim_angle := aim.angle()
	draw_circle(p + Vector2(3, 5), 18.0, Color(0.08, 0.1, 0.12, 0.35))
	# Cloak and armour.
	draw_circle(p, 16.0, Color("2f4a6e"))
	draw_circle(p, 13.5, Color("aeb7c2") if hurt <= 0.0 else Color("e08e7a"))
	draw_arc(p, 11.0, 0, TAU, 24, Color("6d7784"), 2.0, true)
	# Helmet with plume.
	draw_circle(p + Vector2(0, -2), 6.0, Color("84909d"))
	draw_line(p + Vector2(0, -8), p + Vector2(0, -18), Color("d9c27a"), 2.5, true)
	draw_colored_polygon(PackedVector2Array([p + Vector2(0, -18), p + Vector2(10, -13), p + Vector2(0, -9)]), Color("b8523c"))
	# Shield on the side of the enemy.
	var shield_rotation := aim_angle - PI
	var shield_points := PackedVector2Array()
	for point in [Vector2(-20, -9), Vector2(-9, -9), Vector2(-10, 7), Vector2(-14.5, 12), Vector2(-19, 7)]:
		shield_points.append(p + Vector2(point).rotated(shield_rotation))
	draw_colored_polygon(shield_points, Color("3d5f8a"))
	shield_points.append(shield_points[0])
	draw_polyline(shield_points, Color("d9c27a"), 1.5, true)
	# Sword arm raises toward the target and sweeps across it when attacking.
	var angle := aim_angle - 0.9 + swing * 1.9
	var hand := p + Vector2.RIGHT.rotated(angle) * 13.0
	var tip := hand + Vector2.RIGHT.rotated(angle) * 26.0
	draw_line(hand, tip, Color("e4e8ee"), 3.0, true)
	var guard := Vector2.RIGHT.rotated(angle + PI * 0.5) * 5.0
	draw_line(hand - guard, hand + guard, Color("d9c27a"), 3.0, true)
	if swing > 0.0:
		var sweep := swing / 0.28
		draw_arc(p, 27.0, aim_angle - 1.25, aim_angle + 0.5, 12, Color(1.0, 0.92, 0.72, 0.75 * sweep), 2.5, true)
	# Health bar.
	var ratio: float = clampf(float(knight.health) / maxf(1.0, float(knight.health_max)), 0.0, 1.0)
	draw_rect(Rect2(p + Vector2(-20, -32), Vector2(40, 5)), Color(0.06, 0.08, 0.1, 0.85))
	draw_rect(Rect2(p + Vector2(-19, -31), Vector2(38 * ratio, 3)), Color("7fd08a") if ratio > 0.4 else Color("e07a5f"))
