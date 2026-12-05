extends CanvasLayer

# ==================================================
# WELL MENU
#
# Left-side overlay opened by WellZone once the player
# has walked up to a well, sat down, and rested.
# Resting itself (healing, resurrection) already
# happened before this opens, so Exit Well is just
# "get up and go" — there is nothing to confirm or
# commit.
#
# Runs at PROCESS_MODE_ALWAYS (set in the scene) and
# pauses the tree while open, same contract as
# InventoryMenu. The mouse is released while it is
# open so every row can be clicked; Escape also
# closes it. WellZone listens on `closed` to play the
# stand-up animation.
#
# Level Up, Attune Magic and Travel exist disabled:
# the shape of the menu is part of the design language,
# and a row that is greyed out reads as "not yet"
# rather than "missing".
# ==================================================

signal opened
signal closed

@onready var exit_button: Button = $Root/Frame/Margin/VBox/Rows/ExitButton
@onready var level_up_button: Button = $Root/Frame/Margin/VBox/Rows/LevelUpButton
@onready var attune_magic_button: Button = $Root/Frame/Margin/VBox/Rows/AttuneMagicButton
@onready var travel_button: Button = $Root/Frame/Margin/VBox/Rows/TravelButton

var _open: bool = false


func _ready() -> void:
	# Hidden until a well asks for it; pausing is only ever driven by
	# open()/close(), never by visibility.
	visible = false
	add_to_group(&"rest_menu")

	exit_button.pressed.connect(close)

	# Placeholder rows: present, but not yet actionable.
	level_up_button.disabled = true
	attune_magic_button.disabled = true
	travel_button.disabled = true


func _input(event: InputEvent) -> void:
	if not _open:
		return
	# _input rather than _unhandled_input: the menu pauses the tree, and
	# this layer runs at PROCESS_MODE_ALWAYS so Escape always gets here,
	# focus or no focus.
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		close()


func open() -> void:
	if _open:
		return
	_open = true
	visible = true
	get_tree().paused = true

	# The cursor is captured by the player camera during play; a menu
	# you can click needs it back.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	# The contextual prompt belongs to the world, not to this menu:
	# "Rest at the Well" sitting under a menu you are already inside
	# reads as a second thing asking for the same key.
	var prompt := get_tree().get_first_node_in_group(&"interaction_prompt")
	if prompt != null:
		prompt.visible = false

	# The menu works with mouse or keyboard: focus Exit Well so
	# Enter means "get up" too.
	exit_button.grab_focus()
	opened.emit()


func close() -> void:
	if not _open:
		return
	_open = false
	visible = false
	get_tree().paused = false

	# Back to gameplay: recapture the cursor so the camera responds again.
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	# The interactor was frozen while paused, so it never re-emitted
	# target_changed. Repaint by hand or the prompt stays hidden.
	var prompt := get_tree().get_first_node_in_group(&"interaction_prompt")
	if prompt != null and prompt.has_method("repaint"):
		prompt.call("repaint")

	closed.emit()


func is_open() -> bool:
	return _open
