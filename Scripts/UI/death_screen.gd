extends CanvasLayer

# ==================================================
# DEATH SCREEN
#
# Shown a moment after PlayerHealth reports zero, so
# the death clip is visible before the overlay lands.
# Pauses the tree, releases the mouse and offers a
# single Restart button that reloads the current scene
# (the test map, or whatever map the player died in).
# ==================================================

## Seconds after the death clip starts before the screen appears.
@export var show_delay: float = 1.2

## Optional explicit player path. Empty = find the "player" group.
@export var player_path: NodePath

@onready var restart_button: Button = $Root/Frame/Margin/VBox/RestartButton

var _shown: bool = false


func _ready() -> void:
	visible = false
	restart_button.pressed.connect(_restart)

	var health := _player_health()
	if health != null and health.has_signal(&"player_died"):
		health.connect(&"player_died", _on_player_died)
	else:
		push_warning("DeathScreen: no PlayerHealth node found.")


func _player_health() -> Node:
	var player: Node = null
	if not player_path.is_empty():
		player = get_node_or_null(player_path)
	if player == null:
		player = get_tree().get_first_node_in_group(&"player")
	if player == null:
		return null
	return player.get_node_or_null(^"PlayerHealth")


func _on_player_died() -> void:
	if _shown:
		return

	_shown = true
	await get_tree().create_timer(show_delay).timeout
	if not is_inside_tree():
		return

	visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	restart_button.grab_focus()


func _restart() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	# The save manager saves the run, reloads the map, and puts the
	# player at their last well (or the map spawn if they never rested).
	var save_manager := get_node_or_null("/root/SaveManager")
	if save_manager != null and save_manager.has_method("respawn"):
		save_manager.call("respawn")
	else:
		get_tree().reload_current_scene()
