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
	main.progress._set_rank("quick_feet", 1)
	main.progress._set_rank("loose_stride", 2)
	main.progress._set_rank("tough_hide", 1)
	main.progress._set_rank("runner_breeding", 1)
	main._refresh_hud()
	await _snap("orc_hud_closed.png")
	main.hud.toggle_army()
	await _snap("orc_hud_army.png")
	main.hud.toggle_army()
	main._open_camp()
	await _snap("orc_tree_citadel.png")
	main.camp.selected = "strong_jaws"
	main.camp.refresh()
	await _snap("orc_tree_selected.png")
	main._close_camp()
	main.progress.reserve = 160
	main.progress.deploy_count = -1
	main._refresh_hud()
	main._start_raid()
	for frame in range(260):
		await process_frame
	await _snap("orc_raid_defenses.png")
	quit(0)
