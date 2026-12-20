extends SceneTree

# Run with: Godot --path . --script res://tests/screenshot_defenses.gd
# Starts an Outpost raid and frames the first warden while goblins attack it.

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
	var warden = main.defenses.wardens[0]
	for frame in range(1600):
		await physics_frame
		if float(warden.health) <= float(warden.health_max) - 2.0:
			break
	for frame in range(4):
		await process_frame
	main.camera.following = false
	main.camera.overview = false
	main.camera.zoom = Vector2.ONE * 1.35
	main.camera.position = warden.pos + Vector2(-60, -50)
	for frame in range(4):
		await process_frame
	var image := root.get_texture().get_image()
	image.save_png(OUT_DIR + "/orc_knight_tower.png")
	print("saved orc_knight_tower.png warden_alive=", warden.alive, " warden_hp=", snappedf(float(warden.health), 0.1), " arrows=", main.defenses.arrows.size(), " tower_kills=", main.defenses.tower_kills, " knight_kills=", main.defenses.knight_kills)
	quit(0)
