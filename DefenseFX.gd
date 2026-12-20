extends Node2D

# Overlay child of Swarm and Defenses (scene nodes named FX, with a higher
# z_index than their parent). It renders swing arcs, blades, arrows and health
# bars on top of the goblin horde through the parent's _draw_overlay().

var source: Node2D

func _ready() -> void:
	if source == null:
		source = get_parent() as Node2D

func _draw() -> void:
	if source != null:
		source._draw_overlay(self)
