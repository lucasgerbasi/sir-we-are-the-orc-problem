extends PanelContainer

# One map entry in the Campaign tab. Layout lives in ui/MapCard.tscn; setup()
# fills in the name, status, Trophy, challenge medals and Deploy button.

const ThemeKit = preload("res://CampTheme.gd")

signal deploy_requested(level: int)

var map_index := 0

@onready var map_name: Label = $Row/Info/Heading/MapName
@onready var status_label: Label = $Row/Info/Heading/StatusLabel
@onready var current_label: Label = $Row/Info/Heading/CurrentLabel
@onready var trophy_label: Label = $Row/Info/TrophyLabel
@onready var challenge_1: Label = $Row/Info/Challenge1
@onready var challenge_2: Label = $Row/Info/Challenge2
@onready var deploy: Button = $Row/Side/Deploy

func _ready() -> void:
	deploy.pressed.connect(func(): deploy_requested.emit(map_index))

func setup(index: int, progress) -> void:
	map_index = index
	var unlocked: bool = index <= progress.unlocked_level
	var cleared: bool = progress.is_cleared(index)
	var current: bool = index == progress.level
	if current:
		theme_type_variation = &"CardActive"
	elif unlocked:
		theme_type_variation = &"Card"
	else:
		theme_type_variation = &"CardLocked"
	map_name.text = "%d. %s" % [index + 1, progress.NAMES[index]]
	status_label.text = "CLEARED" if cleared else ("READY" if unlocked else "LOCKED")
	status_label.add_theme_color_override("font_color", ThemeKit.SUCCESS if cleared else (ThemeKit.ACCENT if unlocked else ThemeKit.TEXT_DISABLED))
	current_label.visible = current
	trophy_label.text = "Trophy: %s" % progress.trophy_name(index)
	var lines: Array[Label] = [challenge_1, challenge_2]
	var challenges: Array = progress.challenges_for(index)
	for i in range(lines.size()):
		var label := lines[i]
		if i < challenges.size():
			var challenge: Dictionary = challenges[i]
			var earned: bool = progress.medal_earned(str(challenge.id))
			label.text = "%s %s: %s" % ["[X]" if earned else "[ ]", str(challenge.name), str(challenge.desc)]
			label.add_theme_color_override("font_color", ThemeKit.SUCCESS if earned else ThemeKit.TEXT_MUTED)
			label.visible = true
		else:
			label.visible = false
	deploy.disabled = not unlocked
	deploy.text = "Deploy" if unlocked else "Locked"
