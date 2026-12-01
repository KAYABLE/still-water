extends CanvasLayer

# ==================================================
# REST MENU
#
# Full-screen overlay opened by WellZone once the player
# has walked up to a well and rested. Resting itself
# (healing, resurrection) already happened before this
# opens, so closing the menu is just "get up and go" —
# there is nothing to confirm or commit.
#
# Runs at PROCESS_MODE_ALWAYS (set in the scene) and
# pauses the tree while open, same contract as
# InventoryMenu. Escape closes it; the Leave row is
# focused on open so arrow keys and Enter work with no
# mouse.
#
# The Warp and Upgrades rows exist disabled: the shape
# of the menu is part of the design language, and a row
# that is greyed out reads as "not yet" rather than
# "missing".
# ==================================================

signal opened
signal closed

@onready var note: Label = $Root/Frame/Margin/VBox/Note
@onready var rows: VBoxContainer = $Root/Frame/Margin/VBox/Rows
@onready var warp_button: Button = $Root/Frame/Margin/VBox/Rows/WarpButton
@onready var upgrade_button: Button = $Root/Frame/Margin/VBox/Rows/UpgradeButton
@onready var leave_button: Button = $Root/Frame/Margin/VBox/Rows/LeaveButton

var _open: bool = false


func _ready() -> void:
	# Hidden until a well asks for it; pausing is only ever driven by
	# open()/close(), never by visibility.
	visible = false
	add_to_group(&"rest_menu")

	leave_button.pressed.connect(close)

	# Placeholder rows: present, but not yet actionable.
	warp_button.disabled = true
	upgrade_button.disabled = true


func _unhandled_input(event: InputEvent) -> void:
	if not _open:
		return
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		close()


func open() -> void:
	if _open:
		return
	_open = true
	visible = true
	get_tree().paused = true

	# The contextual prompt belongs to the world, not to this menu:
	# "Rest at the Well" sitting under a menu you are already inside
	# reads as a second thing asking for the same key.
	var prompt := get_tree().get_first_node_in_group(&"interaction_prompt")
	if prompt != null:
		prompt.visible = false

	# Only Leave is focusable (the placeholders are disabled), so this
	# both focuses the menu and makes Enter mean "get up".
	leave_button.grab_focus()
	opened.emit()


func close() -> void:
	if not _open:
		return
	_open = false
	visible = false
	get_tree().paused = false

	# The interactor was frozen while paused, so it never re-emitted
	# target_changed. Repaint by hand or the prompt stays hidden.
	var prompt := get_tree().get_first_node_in_group(&"interaction_prompt")
	if prompt != null and prompt.has_method("repaint"):
		prompt.call("repaint")

	closed.emit()


func is_open() -> bool:
	return _open
