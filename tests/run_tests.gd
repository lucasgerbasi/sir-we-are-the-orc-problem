extends SceneTree

# Run with: Godot --headless --path . --script res://tests/run_tests.gd
# Uses a separate save file so it never touches the player's real progress.

const ProgressScript = preload("res://Progression.gd")
const FlowField = preload("res://FlowField.gd")
const TerrainGeometry = preload("res://TerrainGeometry.gd")

var failures := 0

func check(condition: bool, message: String) -> void:
	if condition:
		print("  ok   ", message)
	else:
		failures += 1
		print("  FAIL ", message)

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	_test_tree_rules()
	_test_save_roundtrip()
	await _test_flow_field()
	print("")
	if failures == 0:
		print("ALL TESTS PASSED")
	else:
		print("%d TEST(S) FAILED" % failures)
	quit(1 if failures > 0 else 0)

func _test_tree_rules() -> void:
	print("Progression: tree rules")
	var p: ProgressScript = ProgressScript.new()
	p.save_path = "user://test_progress.cfg"
	p.enabled = true
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p.save_path))
	p.load_state(true)
	check(p.bank == 0 and p.ranks.is_empty(), "new player starts empty")
	check(not p.can_buy_node("quick_feet"), "cannot buy without Scrap")
	p.bank = 500
	check(not p.can_buy_node("runner_breeding"), "locked node needs its parent")
	check(p.node_cost("quick_feet") == 10, "first rank costs base cost")
	check(p.buy_node("quick_feet"), "buy root major")
	check(p.node_rank("quick_feet") == 1 and p.has("quick_feet"), "rank is stored")
	check(not p.can_buy_node("quick_feet"), "max rank blocks more buys")
	check(p.buy_node("loose_stride"), "buy minor rank 1")
	check(p.buy_node("loose_stride"), "buy minor rank 2")
	check(p.bank == 500 - 10 - 4 - 8, "rank prices grow with rank")
	check(is_equal_approx(p.speed_multiplier(), 1.0 + 0.15 + 0.06), "speed bonus adds up")
	check(p.buy_node("tough_hide"), "buy health major")
	check(p.buy_node("unknown_node") == false, "unknown node is rejected")
	check(p.extra_health() == 1, "health major adds one health")
	check(p.buy_node("thick_skin"), "buy health minor")
	check(p.extra_health() == 2, "health minor adds one health")
	var bank_before := p.bank
	p.respec()
	check(p.ranks.is_empty() and p.bank > bank_before, "respec refunds all spent Scrap")
	check(is_equal_approx(p.speed_multiplier(), 1.0), "respec removes speed bonus")
	check(p.recruit_cost() == 5, "recruit cost resets after respec")

func _test_save_roundtrip() -> void:
	print("Progression: save and load")
	var p: ProgressScript = ProgressScript.new()
	p.save_path = "user://test_progress.cfg"
	p.enabled = true
	p.bank = 100
	p.buy_node("quick_feet")
	p.bank = 100
	p.buy_node("loose_stride")
	p.buy_node("loose_stride")
	p.buy_node("scavengers")
	p.reserve = 35
	p.select_level(0)
	p.save_state()
	var loaded: ProgressScript = ProgressScript.new()
	loaded.save_path = "user://test_progress.cfg"
	loaded.load_state(true)
	check(loaded.node_rank("loose_stride") == 2, "ranks survive a save and load")
	check(loaded.has("scavengers"), "owned nodes survive a save and load")
	check(loaded.reserve == 35, "reserve survives a save and load")
	check(is_equal_approx(loaded.reward_multiplier(), 1.25), "effects return after load")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p.save_path))

func _test_flow_field() -> void:
	print("FlowField: maps build and reach the gate")
	for path in ["res://maps/Outpost.tscn", "res://maps/BriarPass.tscn", "res://maps/Citadel.tscn"]:
		var map: Node2D = (load(path) as PackedScene).instantiate()
		root.add_child(map)
		await process_frame
		var layout = map
		var geometry := TerrainGeometry.new()
		geometry.build(layout.regions("Roads"), layout.regions("Walls"), layout.map_size, false)
		var field: Dictionary = FlowField.build(layout, false, geometry)
		var size: Vector2i = field.size
		var walk: PackedByteArray = field.walk
		var dirs: PackedVector2Array = field.dirs
		var spawn: Vector2 = layout.spawn_position()
		var sx := clampi(int(spawn.x / FlowField.CELL), 0, size.x - 1)
		var sy := clampi(int(spawn.y / FlowField.CELL), 0, size.y - 1)
		var spawn_index := sy * size.x + sx
		check(walk[spawn_index] == 1 and dirs[spawn_index].length() > 0.9, "%s has a flow at the spawn" % path)
		var blocked: Dictionary = FlowField.build(layout, true, geometry)
		var blocked_walk: PackedByteArray = blocked.walk
		check(blocked_walk.size() == walk.size(), "%s blocked field has the same size" % path)
		root.remove_child(map)
		map.free()
