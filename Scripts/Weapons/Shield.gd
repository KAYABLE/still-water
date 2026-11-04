extends Node3D

# ==================================================
# SHIELD
#
# Hold-to-block pose flag managed by PlayerDefense.
# ==================================================

var blocking: bool = false


func set_blocking(value: bool) -> void:
	blocking = value
