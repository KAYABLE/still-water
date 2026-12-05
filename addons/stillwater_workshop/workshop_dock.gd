@tool
extends VBoxContainer

# ==================================================
# STILL WATER WORKSHOP DOCK
#
# Three authoring tabs, all writing .tres files under
# res://Resources/Generated and all able to attach the
# result to the selected scene node:
#
#   Enemy     EnemyProfile  -> attach to Enemy.profile
#   Dialogue  DialogueData  -> attach to NPC.dialogue
#   Quest     QuestData     -> attach to NPC.quest
#
# The dock is intentionally a builder, not a live
# inspector: create an asset, attach it, then fine-tune
# it in the Inspector like any other resource.
# ==================================================

const OUTPUT_ROOT: String = "res://Resources/Generated"

var _tabs: TabContainer = null
var _status: Label = null

# ---------- Enemy tab ----------
var _enemy_name: LineEdit = null
var _enemy_health: SpinBox = null
var _enemy_damage: SpinBox = null
var _enemy_range: SpinBox = null
var _enemy_speed: SpinBox = null
var _enemy_rank: OptionButton = null
var _enemy_pearls: SpinBox = null
var _enemy_weapon: EditorResourcePicker = null
var _enemy_drop_picker: EditorResourcePicker = null
var _enemy_drop_label: Label = null
var _enemy_drops: Array[Resource] = []
var _enemy_last: EnemyProfile = null

# ---------- Dialogue tab ----------
var _dialogue_name: LineEdit = null
var _dialogue_speaker: LineEdit = null
var _dialogue_text: TextEdit = null
var _dialogue_last: DialogueData = null

# ---------- Quest tab ----------
var _quest_id: LineEdit = null
var _quest_title: LineEdit = null
var _quest_summary: TextEdit = null
var _quest_objectives: TextEdit = null
var _quest_pearls: SpinBox = null
var _quest_reward_picker: EditorResourcePicker = null
var _quest_reward_label: Label = null
var _quest_rewards: Array[Resource] = []
var _quest_last: QuestData = null


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	custom_minimum_size = Vector2(330, 240)

	var intro := Label.new()
	intro.text = "Still Water Workshop"
	add_child(intro)

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_tabs)

	_build_enemy_tab()
	_build_dialogue_tab()
	_build_quest_tab()

	_status = Label.new()
	_status.text = "Ready."
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", Color(0.62, 0.70, 0.75))
	add_child(_status)


# --------------------------------------------------
# Enemy tab
# --------------------------------------------------

func _build_enemy_tab() -> void:
	var box := _new_tab("Enemy")
	_hint(box, "Builds an EnemyProfile. Attach it to an Enemy, then the scene's own stats and pearls come from this block.")

	_enemy_name = LineEdit.new()
	_enemy_name.placeholder_text = "Ash Knight"
	box.add_child(_row("Name", _enemy_name))

	_enemy_health = _spin(1.0, 100000.0, 1.0, 100.0)
	box.add_child(_row("Max health", _enemy_health))

	_enemy_damage = _spin(0.0, 10000.0, 1.0, 15.0)
	box.add_child(_row("Damage", _enemy_damage))

	_enemy_range = _spin(0.5, 20.0, 0.1, 2.5)
	box.add_child(_row("Attack range", _enemy_range))

	_enemy_speed = _spin(0.5, 20.0, 0.1, 3.5)
	box.add_child(_row("Chase speed", _enemy_speed))

	_enemy_rank = OptionButton.new()
	for rank_name in ["Common", "Elite", "Named", "Boss"]:
		_enemy_rank.add_item(rank_name)
	box.add_child(_row("Rank", _enemy_rank))

	_enemy_pearls = _spin(-1.0, 100000.0, 1.0, -1.0)
	_enemy_pearls.tooltip_text = "-1 uses the rank's default payout."
	box.add_child(_row("Pearls", _enemy_pearls))

	box.add_child(_separator())
	_hint(box, "What it holds: a weapon scene replaces the right-hand weapon. Drops are left on the ground as pickups when it dies.")

	_enemy_weapon = EditorResourcePicker.new()
	_enemy_weapon.base_type = "PackedScene"
	box.add_child(_row("Weapon", _enemy_weapon))

	_enemy_drop_picker = EditorResourcePicker.new()
	_enemy_drop_picker.base_type = "Resource"
	_enemy_drop_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var drop_row := HBoxContainer.new()
	var drop_label := Label.new()
	drop_label.text = "Drop"
	drop_label.custom_minimum_size = Vector2(110, 0)
	drop_row.add_child(drop_label)
	drop_row.add_child(_enemy_drop_picker)
	var add_drop := Button.new()
	add_drop.text = "Add"
	add_drop.pressed.connect(_on_add_enemy_drop)
	drop_row.add_child(add_drop)
	box.add_child(drop_row)

	_enemy_drop_label = Label.new()
	_enemy_drop_label.text = "No drops."
	_enemy_drop_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_enemy_drop_label)

	var clear_drops := Button.new()
	clear_drops.text = "Clear drops"
	clear_drops.pressed.connect(_on_clear_enemy_drops)
	box.add_child(clear_drops)

	box.add_child(_separator())
	_add_actions(
		box,
		"Create .tres",
		_on_create_enemy,
		"Attach to selected Enemy",
		_on_assign_enemy
	)


func _build_enemy_profile() -> EnemyProfile:
	var profile := EnemyProfile.new()
	profile.display_name = _enemy_name.text.strip_edges()
	profile.max_health = _enemy_health.value
	profile.attack_damage = _enemy_damage.value
	profile.attack_range = _enemy_range.value
	profile.chase_speed = _enemy_speed.value
	profile.rank = _enemy_rank.selected
	profile.pearl_reward = int(_enemy_pearls.value)
	profile.weapon_scene = _enemy_weapon.edited_resource as PackedScene

	for item in _enemy_drops:
		profile.drops.append(item)

	return profile


func _on_add_enemy_drop() -> void:
	var resource := _enemy_drop_picker.edited_resource
	if resource == null:
		_set_status("Pick a drop resource first.")
		return

	_enemy_drops.append(resource)
	_refresh_enemy_drops()


func _on_clear_enemy_drops() -> void:
	_enemy_drops.clear()
	_refresh_enemy_drops()


func _refresh_enemy_drops() -> void:
	if _enemy_drops.is_empty():
		_enemy_drop_label.text = "No drops."
		return

	var names := PackedStringArray()
	for item in _enemy_drops:
		names.append(_resource_label(item))
	_enemy_drop_label.text = "Drops: " + ", ".join(names)


func _on_create_enemy() -> void:
	_enemy_last = _build_enemy_profile()
	var path := _save_resource(
		_enemy_last,
		"Enemies",
		_enemy_last.display_name if not _enemy_last.display_name.is_empty() else "enemy"
	)
	if not path.is_empty():
		_set_status("Saved " + path)


func _on_assign_enemy() -> void:
	if _enemy_last == null:
		_enemy_last = _build_enemy_profile()
		var path := _save_resource(
			_enemy_last,
			"Enemies",
			_enemy_last.display_name if not _enemy_last.display_name.is_empty() else "enemy"
		)
		if path.is_empty():
			return

	_assign_selected("profile", _enemy_last, "Enemy")


# --------------------------------------------------
# Dialogue tab
# --------------------------------------------------

func _build_dialogue_tab() -> void:
	var box := _new_tab("Dialogue")
	_hint(box, "Builds a DialogueData asset. One line per page; the dialogue box typewrites each and E advances.")

	_dialogue_name = LineEdit.new()
	_dialogue_name.placeholder_text = "wanderer_intro"
	box.add_child(_row("File name", _dialogue_name))

	_dialogue_speaker = LineEdit.new()
	_dialogue_speaker.placeholder_text = "Wanderer (blank = NPC name)"
	box.add_child(_row("Speaker", _dialogue_speaker))

	var text_label := Label.new()
	text_label.text = "Pages (one per line)"
	box.add_child(text_label)

	_dialogue_text = TextEdit.new()
	_dialogue_text.custom_minimum_size = Vector2(0, 150)
	_dialogue_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	box.add_child(_dialogue_text)

	box.add_child(_separator())
	_add_actions(
		box,
		"Create .tres",
		_on_create_dialogue,
		"Attach to selected NPC",
		_on_assign_dialogue
	)


func _build_dialogue_data() -> DialogueData:
	var data := DialogueData.new()
	data.speaker = _dialogue_speaker.text.strip_edges()

	for line in _dialogue_text.text.split("\n"):
		var trimmed := line.strip_edges()
		if not trimmed.is_empty():
			data.lines.append(trimmed)

	return data


func _on_create_dialogue() -> void:
	_dialogue_last = _build_dialogue_data()
	var file_name := _dialogue_name.text.strip_edges()
	if file_name.is_empty():
		file_name = "dialogue"

	var path := _save_resource(_dialogue_last, "Dialogue", file_name)
	if not path.is_empty():
		_set_status("Saved " + path)


func _on_assign_dialogue() -> void:
	if _dialogue_last == null:
		_dialogue_last = _build_dialogue_data()
		var file_name := _dialogue_name.text.strip_edges()
		if file_name.is_empty():
			file_name = "dialogue"
		var path := _save_resource(_dialogue_last, "Dialogue", file_name)
		if path.is_empty():
			return

	_assign_selected("dialogue", _dialogue_last, "NPC")


# --------------------------------------------------
# Quest tab
# --------------------------------------------------

func _build_quest_tab() -> void:
	var box := _new_tab("Quest")
	_hint(box, "Builds a QuestData asset. Attach it to an NPC and tick gives_quest_on_talk or completes_quest_on_talk.")

	_quest_id = LineEdit.new()
	_quest_id.placeholder_text = "ash_knight"
	box.add_child(_row("ID", _quest_id))

	_quest_title = LineEdit.new()
	_quest_title.placeholder_text = "The Ash Knight"
	box.add_child(_row("Title", _quest_title))

	var summary_label := Label.new()
	summary_label.text = "Summary"
	box.add_child(summary_label)

	_quest_summary = TextEdit.new()
	_quest_summary.custom_minimum_size = Vector2(0, 80)
	_quest_summary.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	box.add_child(_quest_summary)

	var objective_label := Label.new()
	objective_label.text = "Objectives (one per line)"
	box.add_child(objective_label)

	_quest_objectives = TextEdit.new()
	_quest_objectives.custom_minimum_size = Vector2(0, 90)
	_quest_objectives.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	box.add_child(_quest_objectives)

	_quest_pearls = _spin(0.0, 100000.0, 1.0, 0.0)
	box.add_child(_row("Reward pearls", _quest_pearls))

	_quest_reward_picker = EditorResourcePicker.new()
	_quest_reward_picker.base_type = "Resource"
	_quest_reward_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var reward_row := HBoxContainer.new()
	var reward_label := Label.new()
	reward_label.text = "Reward item"
	reward_label.custom_minimum_size = Vector2(110, 0)
	reward_row.add_child(reward_label)
	reward_row.add_child(_quest_reward_picker)
	var add_reward := Button.new()
	add_reward.text = "Add"
	add_reward.pressed.connect(_on_add_quest_reward)
	reward_row.add_child(add_reward)
	box.add_child(reward_row)

	_quest_reward_label = Label.new()
	_quest_reward_label.text = "No reward items."
	_quest_reward_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_quest_reward_label)

	var clear_rewards := Button.new()
	clear_rewards.text = "Clear reward items"
	clear_rewards.pressed.connect(_on_clear_quest_rewards)
	box.add_child(clear_rewards)

	box.add_child(_separator())
	_add_actions(
		box,
		"Create .tres",
		_on_create_quest,
		"Attach to selected NPC",
		_on_assign_quest
	)


func _build_quest_data() -> QuestData:
	var quest := QuestData.new()
	quest.id = StringName(_quest_id.text.strip_edges())
	quest.title = _quest_title.text.strip_edges()
	quest.summary = _quest_summary.text.strip_edges()
	quest.reward_pearls = int(_quest_pearls.value)

	for line in _quest_objectives.text.split("\n"):
		var trimmed := line.strip_edges()
		if not trimmed.is_empty():
			quest.objectives.append(trimmed)

	for item in _quest_rewards:
		quest.reward_items.append(item)

	return quest


func _on_add_quest_reward() -> void:
	var resource := _quest_reward_picker.edited_resource
	if resource == null:
		_set_status("Pick a reward item first.")
		return

	_quest_rewards.append(resource)
	_refresh_quest_rewards()


func _on_clear_quest_rewards() -> void:
	_quest_rewards.clear()
	_refresh_quest_rewards()


func _refresh_quest_rewards() -> void:
	if _quest_rewards.is_empty():
		_quest_reward_label.text = "No reward items."
		return

	var names := PackedStringArray()
	for item in _quest_rewards:
		names.append(_resource_label(item))
	_quest_reward_label.text = "Rewards: " + ", ".join(names)


func _on_create_quest() -> void:
	_quest_last = _build_quest_data()
	var file_name := String(_quest_last.id)
	if file_name.is_empty():
		file_name = _quest_last.title
	if file_name.is_empty():
		file_name = "quest"

	var path := _save_resource(_quest_last, "Quests", file_name)
	if not path.is_empty():
		_set_status("Saved " + path)


func _on_assign_quest() -> void:
	if _quest_last == null:
		_quest_last = _build_quest_data()
		var file_name := String(_quest_last.id)
		if file_name.is_empty():
			file_name = _quest_last.title
		if file_name.is_empty():
			file_name = "quest"
		var path := _save_resource(_quest_last, "Quests", file_name)
		if path.is_empty():
			return

	_assign_selected("quest", _quest_last, "NPC")


# --------------------------------------------------
# Shared helpers
# --------------------------------------------------

func _new_tab(title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED

	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	scroll.add_child(box)

	_tabs.add_child(scroll)
	return box


func _row(label_text: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()

	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size = Vector2(110, 0)
	row.add_child(label)

	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row


func _spin(minimum: float, maximum: float, step: float, value: float) -> SpinBox:
	var spin := SpinBox.new()
	spin.min_value = minimum
	spin.max_value = maximum
	spin.step = step
	spin.value = value
	return spin


func _hint(parent: Control, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Color(0.62, 0.70, 0.75))
	parent.add_child(label)


func _separator() -> HSeparator:
	return HSeparator.new()


func _add_actions(
	parent: Control,
	create_text: String,
	create_callable: Callable,
	assign_text: String,
	assign_callable: Callable
) -> void:
	var create_button := Button.new()
	create_button.text = create_text
	create_button.pressed.connect(create_callable)
	parent.add_child(create_button)

	var assign_button := Button.new()
	assign_button.text = assign_text
	assign_button.pressed.connect(assign_callable)
	parent.add_child(assign_button)


func _resource_label(resource: Resource) -> String:
	if resource == null:
		return "?"

	var display := resource.get("display_name")
	if display != null and not String(display).is_empty():
		return String(display)

	if not resource.resource_path.is_empty():
		return resource.resource_path.get_file().get_basename()

	return resource.get_class()


func _save_resource(resource: Resource, folder: String, base_name: String) -> String:
	var directory := OUTPUT_ROOT.path_join(folder)
	var absolute := ProjectSettings.globalize_path(directory)
	if not DirAccess.dir_exists_absolute(absolute):
		var make_error := DirAccess.make_dir_recursive_absolute(absolute)
		if make_error != OK:
			_set_status("Could not create %s (%s)." % [directory, error_string(make_error)])
			return ""

	var file_name := _slug(base_name)
	if file_name.is_empty():
		file_name = "untitled"

	var path := directory.path_join(file_name + ".tres")
	var save_error := ResourceSaver.save(resource, path)
	if save_error != OK:
		_set_status("Save failed for %s (%s)." % [path, error_string(save_error)])
		return ""

	EditorInterface.get_resource_filesystem().scan()
	return path


func _slug(text: String) -> String:
	var slug := text.strip_edges().to_lower()
	for character in [" ", "/", "\\", ":", "*", "?", "\"", "<", ">", "|", "."]:
		slug = slug.replace(character, "_")

	while slug.contains("__"):
		slug = slug.replace("__", "_")
	while slug.begins_with("_"):
		slug = slug.substr(1)
	while slug.ends_with("_"):
		slug = slug.substr(0, slug.length() - 1)

	return slug


func _selected_node() -> Node:
	var selection := EditorInterface.get_selection()
	if selection == null:
		return null

	var nodes := selection.get_selected_nodes()
	if nodes.is_empty():
		return null
	return nodes[0]


func _has_property(node: Node, property_name: String) -> bool:
	for info in node.get_property_list():
		if String(info.name) == property_name:
			return true
	return false


func _assign_selected(property_name: String, resource: Resource, expected: String) -> void:
	var node := _selected_node()
	if node == null:
		_set_status("Select a %s in the scene tree first." % expected)
		return

	if not _has_property(node, property_name):
		_set_status("Selected node has no '%s' property. Select a %s." % [property_name, expected])
		return

	var undo := EditorInterface.get_editor_undo_redo()
	undo.create_action("Attach %s to %s" % [property_name, node.name])
	undo.add_do_property(node, property_name, resource)
	undo.add_undo_property(node, property_name, node.get(property_name))
	undo.commit_action()

	_set_status("Attached to %s." % node.name)


func _set_status(text: String) -> void:
	if _status != null:
		_status.text = text
