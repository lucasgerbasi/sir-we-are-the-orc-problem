extends SceneTree

# Run with: Godot --path . --script res://tests/screenshot_defenses.gd
# Starts an Outpost raid and frames the first knight and nearby archer tower.

const OUT_DIR := "C:/Users/lucas/AppData/Local/Temp"

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	main.save_progress = false
	main.start_level = 0
	root.add_child(main)
	await process_frame
	await process_frame
	main.progress.reserve = 140
	main.progress.deploy_count = -1
	main._prepare_raid()
	main._refresh_hud()
	main._start_raid()
	for frame in range(140):
		await process_frame
	var knight = main.defenses.knights[0]
	main.camera.following = false
	main.camera.overview = false
	main.camera.zoom = Vector2.ONE * 1.35
	main.camera.position = knight.pos + Vector2(-90, -70)
	var closest := INF
	for frame in range(120):
		await process_frame
		var nearest: Vector2 = main.swarm.nearest_in_radius(knight.pos, 9999.0)
		closest = minf(closest, nearest.distance_to(knight.pos))
	var image := root.get_texture().get_image()
	image.save_png(OUT_DIR + "/orc_knight_tower.png")
	print("saved orc_knight_tower.png knight_alive=", knight.alive, " knight_hp=", snappedf(float(knight.health), 0.1), " closest_goblin=", snappedf(closest, 0.1), " arrows=", main.defenses.arrows.size())
	quit(0)
