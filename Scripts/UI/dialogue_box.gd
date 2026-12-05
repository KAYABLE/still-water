extends CanvasLayer

# ==================================================
# DIALOGUE BOX
#
# Visual-novel style box along the bottom of the
# screen. Opened by a story NPC with a speaker name
# and a list of pages; the interact key (E) finishes
# the typewriter reveal and then advances, and closes
# the box after the last page. Escape skips to the end
# of the conversation.
#
# The world is not paused: the player is simply control
# locked by the NPC while the box is open, so the scene
# keeps breathing behind the text.
# ==================================================

signal closed

## Characters revealed per second. Pressing the interact key completes
## the current page instantly.
@export var reveal_speed: float = 55.0

@onready var speaker_label: Label = $Root/Frame/Margin/VBox/Speaker
@onready var text_label: Label = $Root/Frame/Margin/VBox/Text
@onready var hint_label: Label = $Root/Frame/Margin/VBox/Hint

var _open: bool = false
var _lines: Array[String] = []
var _index: int = 0
var _revealed: float = 0.0
var _revealing: bool = false


func _ready() -> void:
	visible = false
	add_to_group(&"dialogue_box")
	set_process(false)

	# The NPC's zone goes on cooldown the moment it is used, which makes
	# the interactor re-emit its target. Keep the world prompt hidden for
	# as long as the box is open, otherwise a greyed "Talk" flickers
	# under the text.
	var interactor := get_tree().get_first_node_in_group(&"player_interactor")
	if interactor != null and interactor.has_signal(&"target_changed"):
		interactor.connect(&"target_changed", _on_target_changed)


func _process(delta: float) -> void:
	if not _revealing:
		return

	_revealed += reveal_speed * delta
	text_label.visible_characters = int(_revealed)
	if int(_revealed) >= text_label.get_total_character_count():
		_finish_reveal()


func open(speaker: String, lines: Array[String]) -> void:
	if _open:
		return

	_lines.clear()
	for line in lines:
		_lines.append(line)
	if _lines.is_empty():
		return

	_open = true
	visible = true
	_index = 0
	speaker_label.text = speaker
	_hide_prompt()
	_set_hud_hidden(true)
	_show_line()


func close() -> void:
	if not _open:
		return
	_open = false
	visible = false
	_revealing = false
	set_process(false)
	_repaint_prompt()
	_set_hud_hidden(false)
	closed.emit()


func is_open() -> bool:
	return _open


# ---------- Pages ----------

func _show_line() -> void:
	text_label.text = _lines[_index]
	text_label.visible_characters = 0
	_revealed = 0.0
	_revealing = true
	set_process(true)
	_update_hint()


func _finish_reveal() -> void:
	_revealing = false
	text_label.visible_characters = -1
	set_process(false)
	_update_hint()


func _update_hint() -> void:
	var last := _index >= _lines.size() - 1
	hint_label.text = "E — close" if last else "E — next"


func _input(event: InputEvent) -> void:
	if not _open:
		return

	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		close()
		return

	if not _is_advance(event):
		return

	get_viewport().set_input_as_handled()

	if _revealing:
		_finish_reveal()
	elif _index < _lines.size() - 1:
		_index += 1
		_show_line()
	else:
		close()


func _is_advance(event: InputEvent) -> bool:
	if InputMap.has_action(&"interact"):
		return event.is_action_pressed(&"interact")
	return event.is_action_pressed(&"ui_accept")


# ---------- Prompt ----------

func _on_target_changed(_zone: InteractionZone) -> void:
	if _open:
		_hide_prompt()

# The contextual prompt belongs to the world. It sits under the box
# otherwise, still asking for the key that is advancing the text.
func _hide_prompt() -> void:
	var prompt := get_tree().get_first_node_in_group(&"interaction_prompt")
	if prompt != null:
		prompt.visible = false


func _repaint_prompt() -> void:
	var prompt := get_tree().get_first_node_in_group(&"interaction_prompt")
	if prompt != null and prompt.has_method("repaint"):
		prompt.call("repaint")


# ---------- HUD ----------

## The bottom-left quick-slots, health and stamina sit exactly where the
## dialogue frame lands. Hide the whole HUD while reading, then restore
## it when the box closes.
func _set_hud_hidden(hidden: bool) -> void:
	for node in get_tree().get_nodes_in_group(&"hud"):
		if node is CanvasLayer or node is Control:
			node.visible = not hidden
