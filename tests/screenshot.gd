extends SceneTree

# Run with: Godot --path . --script res://tests/screenshot.gd
# Writes preview images to the system temp folder, then quits.

const OUT_DIR := "C:/Users/lucas/AppData/Local/Temp"

func _init() -> void:
	call_deferred("_run")

func _snap(name: String) -> void:
	await process_frame
	await process_frame
	await process_frame
	var image := root.get_texture().get_image()
	image.save_png(OUT_DIR + "/" + name)
	print("saved ", name, " ", image.get_size())

func _run() -> void:
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	main.save_progress = false
	main.start_level = 2
	root.add_child(main)
	await process_frame
	await process_frame
	main.progress.bank = 64
	main.progress.trophies = 4
	main.progress.cleared.append(0)
	main.progress.cleared.append(1)
	main.progress.medals.append("outpost_swift")
	main.progress._set_rank("muster", 1)
	main.progress._set_rank("packed_camps", 2)
	main.progress._set_rank("cunning", 1)
	main.progress._set_rank("tall_banner", 1)
	main._refresh_hud()
	await _snap("orc_hud_closed.png")
	main._open_camp("campaign")
	await _snap("orc_hub_campaign.png")
	main.camp.set_tab("warband")
	await _snap("orc_hub_warband.png")
	main.camp.set_tab("arsenal")
	await _snap("orc_tree_citadel.png")
	main.camp.selected = "gold_nose"
	main.camp.refresh()
	await _snap("orc_tree_selected.png")
	main.camp.selected = "warboss"
	main.camp.refresh()
	await _snap("orc_tree_trophy.png")
	main._close_camp()
	main.progress.reserve = 160
	main.progress.deploy_count = -1
	main._refresh_hud()
	main._start_raid()
	for frame in range(12):
		await process_frame
	main.hud.trigger_ability(0)
	await _snap("orc_raid_armed.png")
	var cast_point: Vector2 = main.navigation.spawn_position + Vector2(70, -30)
	if not main.navigation._safe(cast_point, 6.0):
		cast_point = main.navigation.relocate(cast_point)
	main._cast_ability(0, cast_point)
	await _snap("orc_raid_hud.png")
	for frame in range(260):
		await process_frame
	await _snap("orc_raid_defenses.png")
	quit(0)
