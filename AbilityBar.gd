extends Control

# Ability bar logic. The scene (ui/AbilityBar.tscn) holds the hint label and
# three AbilitySlot nodes; this script owns the slots, timers and loadout.

const Abilities = preload("res://Abilities.gd")

signal ability_requested(index: int)
signal slot_edit_requested(index: int)

const SLOT_COUNT := 3

var slots: Array[String] = ["", "", ""]
var cooldown_left := PackedFloat32Array([0.0, 0.0, 0.0])
var active_left := PackedFloat32Array([0.0, 0.0, 0.0])
var active := false
var editable := false
var was_active := false
var hovered := -1
var armed := -1
var cooldown_scale := 1.0

@onready var hint: Label = $Hint
@onready var slot_nodes: Array[Control] = [$Slots/Slot0, $Slots/Slot1, $Slots/Slot2]

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	for i in range(slot_nodes.size()):
		slot_nodes[i].index = i
		slot_nodes[i].bar = self
	_sync_look()

func _sync_look() -> void:
	if hint != null:
		hint.visible = editable
	for slot in slot_nodes:
		if slot != null:
			slot.queue_redraw()

func configure(ids: Array, new_cooldown_scale: float = 1.0) -> void:
	cooldown_scale = clampf(new_cooldown_scale, 0.2, 2.0)
	var changed := false
	for i in range(SLOT_COUNT):
		var id := str(ids[i]) if i < ids.size() else ""
		if slots[i] != id:
			slots[i] = id
			changed = true
	if changed:
		reset_cooldowns()
	_sync_look()

func reset_cooldowns() -> void:
	for i in range(SLOT_COUNT):
		cooldown_left[i] = 0.0
		active_left[i] = 0.0
	armed = -1
	hovered = -1
	_sync_look()

func set_active(value: bool) -> void:
	if value and not was_active:
		reset_cooldowns()
	was_active = value
	active = value
	if not active:
		armed = -1
		hovered = -1
	visible = active or editable
	_sync_look()

func set_editable(value: bool) -> void:
	editable = value
	if not editable:
		hovered = -1
	visible = active or editable
	_sync_look()

func can_cast(index: int) -> bool:
	if not active or index < 0 or index >= SLOT_COUNT:
		return false
	if slots[index].is_empty() or cooldown_left[index] > 0.0:
		return false
	return not Abilities.get_def(slots[index]).is_empty()

func try_activate(index: int) -> bool:
	if editable:
		slot_edit_requested.emit(index)
		return true
	if not can_cast(index):
		return false
	var def: Dictionary = Abilities.get_def(slots[index])
	if str(def.get("targeting", "")) == "ground":
		armed = -1 if armed == index else index
		_sync_look()
		return true
	if not cast(index):
		return false
	ability_requested.emit(index)
	return true

func cast(index: int) -> bool:
	if not can_cast(index):
		return false
	var def: Dictionary = Abilities.get_def(slots[index])
	cooldown_left[index] = INF if bool(def.get("once", false)) else float(def.cooldown) * cooldown_scale
	active_left[index] = float(def.duration)
	if armed == index:
		armed = -1
	_sync_look()
	return true

func cancel() -> bool:
	if armed < 0:
		return false
	armed = -1
	_sync_look()
	return true

func _process(delta: float) -> void:
	if not active:
		return
	for i in range(SLOT_COUNT):
		if cooldown_left[i] > 0.0:
			cooldown_left[i] = maxf(0.0, cooldown_left[i] - delta)
		if active_left[i] > 0.0:
			active_left[i] = maxf(0.0, active_left[i] - delta)
