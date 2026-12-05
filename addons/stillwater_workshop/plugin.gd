@tool
extends EditorPlugin

# ==================================================
# STILL WATER WORKSHOP
#
# Adds one dock (bottom-right) with three authoring
# tabs: Enemy, Dialogue, Quest. Each tab writes a .tres
# under res://Resources/Generated and can attach it to
# the selected node in one click.
# ==================================================

const WorkshopDock := preload("res://addons/stillwater_workshop/workshop_dock.gd")

var _dock: Control = null


func _enter_tree() -> void:
	_dock = WorkshopDock.new()
	_dock.name = "Workshop"
	add_control_to_dock(DOCK_SLOT_RIGHT_BL, _dock)


func _exit_tree() -> void:
	if _dock != null:
		remove_control_from_docks(_dock)
		_dock.queue_free()
		_dock = null
