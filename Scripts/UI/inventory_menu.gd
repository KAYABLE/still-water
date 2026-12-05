extends CanvasLayer

# ==================================================
# INVENTORY MENU
#
# Two views in one full-screen overlay:
#
#   Items      (I)   everything the player owns, in
#                    a grid with a detail panel and
#                    a Drop action
#   Equipment  (Tab) the loadout — magic on top, two
#                    right-hand and two left-hand slots,
#                    and ten item slots for consumables
#
# Clicking an equipment slot opens a picker listing only
# the compatible items the player currently owns; picking
# one slots it there, Empty clears the slot. An item that
# left the inventory is never shown in the equipment view.
#
# I opens on the items view and closes the menu.
# Tab opens on the equipment view and toggles back to
# items while open. Escape closes the menu. The node runs at PROCESS_MODE_ALWAYS (set in
# the scene) so it keeps receiving input while the tree
# is paused, and closing always recaptures the mouse for
# gameplay.
# ==================================================

const ITEM_CELL := preload("res://Scenes/UI/ItemCell.tscn")
const EQUIP_SLOT := preload("res://Scenes/UI/EquipmentSlot.tscn")

const SPELL_SLOT_COUNT := 3
const HAND_SLOT_COUNT := 2
const ITEM_SLOT_COUNT := 10

@export var inventory_path: NodePath = ^"../Player/Inventory"
@export var equipment_path: NodePath = ^"../Player/EquipmentController"

@onready var title_label: Label = $Root/Frame/Margin/VBox/Header/Title
@onready var items_tab: Button = $Root/Frame/Margin/VBox/Tabs/ItemsTab
@onready var equipment_tab: Button = $Root/Frame/Margin/VBox/Tabs/EquipmentTab
@onready var items_view: Control = $Root/Frame/Margin/VBox/Content/ItemsView
@onready var equipment_view: Control = $Root/Frame/Margin/VBox/Content/EquipmentView

@onready var grid: GridContainer = $Root/Frame/Margin/VBox/Content/ItemsView/Scroll/Grid
@onready var detail_icon: TextureRect = $Root/Frame/Margin/VBox/Content/ItemsView/Detail/DetailIcon
@onready var detail_name: Label = $Root/Frame/Margin/VBox/Content/ItemsView/Detail/DetailName
@onready var detail_desc: Label = $Root/Frame/Margin/VBox/Content/ItemsView/Detail/DetailDesc
@onready var detail_stats: Label = $Root/Frame/Margin/VBox/Content/ItemsView/Detail/DetailStats
@onready var equip_button: Button = $Root/Frame/Margin/VBox/Content/ItemsView/Detail/EquipButton
@onready var drop_button: Button = $Root/Frame/Margin/VBox/Content/ItemsView/Detail/DropButton

@onready var magic_row: HBoxContainer = $Root/Frame/Margin/VBox/Content/EquipmentView/MagicBlock/MagicRow
@onready var hands_row: HBoxContainer = $Root/Frame/Margin/VBox/Content/EquipmentView/HandsBlock/HandsRow
@onready var items_grid: GridContainer = $Root/Frame/Margin/VBox/Content/EquipmentView/ItemsBlock/ItemsGrid
@onready var unequip_all_button: Button = $Root/Frame/Margin/VBox/Content/EquipmentView/ActionsRow/UnequipAllButton

@onready var picker: PanelContainer = $Root/Picker
@onready var picker_title: Label = $Root/Picker/Margin/VBox/PickerTitle
@onready var picker_list: VBoxContainer = $Root/Picker/Margin/VBox/PickerScroll/PickerList
@onready var picker_empty: Button = $Root/Picker/Margin/VBox/Actions/PickerEmpty
@onready var picker_cancel: Button = $Root/Picker/Margin/VBox/Actions/PickerCancel

var _open: bool = false
var _view: StringName = &"items"
var _inventory: Node = null
var _equipment: Node = null
var _selected: Resource = null

## Slot the picker is editing: controller slot key plus its position.
var _picker_slot: StringName = &"right"
var _picker_index: int = 0


func _ready() -> void:
	# Hidden until asked for; pausing is only ever driven
	# by open()/close(), never by visibility.
	visible = false
	picker.visible = false
	_ensure_input_actions()

	_inventory = get_node_or_null(inventory_path)
	_equipment = get_node_or_null(equipment_path)

	items_tab.pressed.connect(_set_view.bind(&"items"))
	equipment_tab.pressed.connect(_set_view.bind(&"equipment"))
	equip_button.pressed.connect(_on_equip_pressed)
	drop_button.pressed.connect(_on_drop_pressed)
	unequip_all_button.pressed.connect(_on_unequip_all_pressed)
	picker_empty.pressed.connect(_on_picker_empty_pressed)
	picker_cancel.pressed.connect(_on_picker_cancel_pressed)

	# Paint once so the first open is instant.
	_refresh_inventory_view()
	_refresh_equipment_view()
	_set_view(&"items")


func _input(event: InputEvent) -> void:
	# Another full-screen menu (the rest menu) owns the screen; don't
	# stack this one on top of it.
	var rest_menu := get_tree().get_first_node_in_group(&"rest_menu")
	if rest_menu != null and rest_menu.has_method("is_open") and rest_menu.call("is_open"):
		return

	if event.is_action_pressed(&"toggle_inventory"):
		get_viewport().set_input_as_handled()
		if _open and _view == &"items":
			close()
		else:
			open(&"items")
	elif event.is_action_pressed(&"toggle_equipment"):
		get_viewport().set_input_as_handled()
		if _open and _view == &"equipment":
			_set_view(&"items")
		else:
			open(&"equipment")
	elif _open and event.is_action_pressed(&"ui_cancel"):
		# Escape always leaves the menu (and any open picker) and hands
		# the game back with the mouse captured.
		get_viewport().set_input_as_handled()
		close()


# ---------- Open / close ----------

func open(view: StringName = &"items") -> void:
	_open = true
	visible = true
	picker.visible = false
	get_tree().paused = true
	# The player camera captures the cursor during play; every menu
	# that expects clicking releases it while open.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# Re-read every open: cheap at this size and picks up items
	# gained since the last visit.
	_refresh_inventory_view()
	_set_view(view)


func close() -> void:
	if not _open:
		return
	_open = false
	visible = false
	picker.visible = false
	get_tree().paused = false

	# Back to gameplay: the camera needs the cursor captured again,
	# whatever it was doing before the menu opened.
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func is_open() -> bool:
	return _open


func _set_view(view: StringName) -> void:
	_view = view
	var items := view == &"items"
	items_view.visible = items
	equipment_view.visible = not items
	title_label.text = "Inventory" if items else "Equipment"
	items_tab.button_pressed = items
	equipment_tab.button_pressed = not items
	picker.visible = false

	if items:
		_refresh_inventory_view()
	else:
		_refresh_equipment_view()


# ---------- Items view ----------

func _refresh_inventory_view() -> void:
	# remove_child first: queue_free'd children would linger in
	# the grid (and in get_child_count) until end of frame.
	for child in grid.get_children():
		grid.remove_child(child)
		child.queue_free()

	_selected = null
	equip_button.disabled = true
	drop_button.disabled = true
	detail_icon.texture = null
	detail_name.text = ""
	detail_desc.text = ""
	detail_stats.text = ""

	if _inventory == null:
		return

	var cells: Array = []
	for entry in _inventory.entries:
		if entry.item == null:
			continue
		var cell := ITEM_CELL.instantiate()
		grid.add_child(cell)
		cell.setup(entry.item, entry.count)
		cell.pressed.connect(_on_cell_pressed)
		cells.append(cell)

	if not cells.is_empty():
		_select(cells[0].item)


func _on_cell_pressed(item: Resource) -> void:
	_select(item)


func _select(item: Resource) -> void:
	_selected = item
	_update_detail()


func _update_detail() -> void:
	var item := _selected
	if item == null:
		equip_button.disabled = true
		drop_button.disabled = true
		return
	if "icon" in item:
		detail_icon.texture = item.get("icon") as Texture2D
	if "display_name" in item:
		detail_name.text = str(item.get("display_name"))
	if "description" in item:
		detail_desc.text = str(item.get("description"))
	_update_stats(item)
	equip_button.disabled = _slot_for_item(item) == &""
	drop_button.disabled = false


func _update_stats(item: Resource) -> void:
	# Type-specific stat lines, read straight off the resource.
	var lines: PackedStringArray = []
	if item is WeaponData:
		lines.append("Damage: %s" % item.damage)
		lines.append("Stamina cost: %s" % item.stamina_cost)
		lines.append("Moveset: %s" % item.moveset_id)
	elif item is ShieldData:
		lines.append("Stability: %s" % item.stability)
		lines.append("Physical block: %s" % item.physical_block)
		lines.append("Parry: %s" % ("yes" if item.can_parry else "no"))
	elif item is SpellData:
		lines.append("FP cost: %s" % item.fp_cost)
		lines.append("Stamina cost: %s" % item.stamina_cost)
	elif item is ConsumableData:
		lines.append("Effect: %s" % item.effect_id)
		lines.append("Value: %s" % item.effect_value)
		lines.append("Max stack: %s" % item.max_stack)
	detail_stats.text = "\n".join(lines)


func _on_equip_pressed() -> void:
	if _selected == null or _equipment == null:
		return
	var slot := _slot_for_item(_selected)
	if slot == &"":
		return
	_equipment.call("equip_to_slot", slot, _selected)
	# Stay open: players often equip several things in a row.
	_refresh_inventory_view()
	_refresh_equipment_view()


func _on_drop_pressed() -> void:
	if _selected == null or _inventory == null:
		return

	var item := _selected
	# Owned items only can be equipped, so clear the loadout first.
	if _equipment != null and _equipment.has_method("unequip_item"):
		_equipment.call("unequip_item", item)

	if bool(_inventory.call("drop_item", item)):
		_selected = null
		_refresh_inventory_view()
		_refresh_equipment_view()


func _slot_for_item(item: Resource) -> StringName:
	# The item's type decides which quick-slot bank receives it.
	if item is WeaponData:
		return &"right"
	if item is ShieldData:
		return &"left"
	if item is SpellData:
		return &"spell"
	if item is ConsumableData:
		return &"consumable"
	return &""


# ---------- Equipment view ----------

func _refresh_equipment_view() -> void:
	# The equipment banks mirror the inventory: anything dropped (or
	# otherwise gone) must not keep showing in a slot.
	if (
		_equipment != null
		and _inventory != null
		and _inventory.is_node_ready()
		and _equipment.has_method("prune_unowned")
	):
		_equipment.call("prune_unowned", Callable(_inventory, "owns"))

	_clear_row(hands_row)
	_clear_row(magic_row)
	_clear_row(items_grid)

	var right := _slot_array(&"right")
	var left := _slot_array(&"left")
	var spells := _slot_array(&"spell")
	var consumables := _slot_array(&"consumable")

	# Hands: every slot is drawn, with the active one marked.
	for i in HAND_SLOT_COUNT:
		_add_slot(
			hands_row, "Right Hand %d" % (i + 1), _slot_at(right, i),
			&"right", i, i == _active_index(&"right")
		)
	for i in HAND_SLOT_COUNT:
		_add_slot(
			hands_row, "Left Hand %d" % (i + 1), _slot_at(left, i),
			&"left", i, i == _active_index(&"left")
		)

	# Magic: the spell bank behind the top slot.
	for i in SPELL_SLOT_COUNT:
		_add_slot(
			magic_row, "Spell %d" % (i + 1), _slot_at(spells, i),
			&"spell", i, i == _active_index(&"spell")
		)

	# Items: ten consumable slots (flask, bombs, ...).
	for i in ITEM_SLOT_COUNT:
		_add_slot(
			items_grid, "Item %d" % (i + 1), _slot_at(consumables, i),
			&"consumable", i, i == _active_index(&"consumable")
		)


func _slot_array(slot: StringName) -> Array:
	if _equipment == null:
		return []
	var slots = _equipment.call("get_slot_array", slot)
	return slots if slots is Array else []


func _slot_at(slots: Array, index: int) -> Resource:
	if index < 0 or index >= slots.size():
		return null
	return slots[index] as Resource


func _active_index(slot: StringName) -> int:
	if _equipment == null:
		return -1
	return int(_equipment.call("get_active_index", slot))


func _slot_sub(slot: StringName, item: Resource, index: int) -> String:
	if item == null:
		if slot == &"right" and index == 0:
			return "empty  ·  fists"
		return "empty"

	match slot:
		&"spell":
			return "FP %s" % item.get("fp_cost")
		&"consumable":
			var count := 0
			if _inventory != null:
				count = int(_inventory.call("get_count", item))
			return "x%d" % count
	return _item_kind(item)


func _item_kind(item: Resource) -> String:
	if item is WeaponData:
		return "Weapon"
	if item is ShieldData:
		return "Shield"
	if item is SpellData:
		return "Spell"
	if item is ConsumableData:
		return "Consumable"
	return "Item"


func _add_slot(
	row: Container,
	slot_name: String,
	item: Resource,
	slot_key: StringName,
	index: int,
	active: bool
) -> void:
	var card := EQUIP_SLOT.instantiate()
	row.add_child(card)
	card.setup(slot_name, item, _slot_sub(slot_key, item, index), active)
	card.pressed.connect(_open_picker.bind(slot_key, index))


func _clear_row(row: Container) -> void:
	for child in row.get_children():
		row.remove_child(child)
		child.queue_free()


# ---------- Slot picker ----------

func _open_picker(slot_key: StringName, index: int) -> void:
	if _equipment == null:
		return

	_picker_slot = slot_key
	_picker_index = index
	picker_title.text = "%s %d" % [_slot_title(slot_key), index + 1]

	for child in picker_list.get_children():
		picker_list.remove_child(child)
		child.queue_free()

	var items := _compatible_items(slot_key)
	if items.is_empty():
		var note := Label.new()
		note.text = "No compatible items in your inventory."
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		picker_list.add_child(note)
	else:
		for item in items:
			var button := Button.new()
			button.text = str(item.get("display_name"))
			if "icon" in item:
				button.icon = item.get("icon") as Texture2D
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.pressed.connect(_on_picker_item_chosen.bind(item))
			picker_list.add_child(button)

	picker_empty.disabled = _slot_item(slot_key, index) == null
	picker.visible = true


## Items the player owns that can go into this slot. The inventory is the
## source of truth: an item the player no longer carries never appears.
func _compatible_items(slot_key: StringName) -> Array:
	var items: Array = []
	if _inventory == null:
		return items

	for entry in _inventory.entries:
		var item: Resource = entry.item
		if item == null or items.has(item):
			continue

		match slot_key:
			&"right", &"left":
				if item is EquipmentData:
					items.append(item)
			&"spell":
				if item is SpellData:
					items.append(item)
			&"consumable":
				if item is ConsumableData:
					items.append(item)

	return items


func _slot_item(slot_key: StringName, index: int) -> Resource:
	var slots := _slot_array(slot_key)
	return _slot_at(slots, index)


func _slot_title(slot_key: StringName) -> String:
	match slot_key:
		&"right":
			return "Right Hand"
		&"left":
			return "Left Hand"
		&"spell":
			return "Spell"
		&"consumable":
			return "Item"
	return "Slot"


func _on_picker_item_chosen(item: Resource) -> void:
	if _equipment == null:
		return
	_equipment.call("equip_to_index", _picker_slot, _picker_index, item)
	picker.visible = false
	_refresh_equipment_view()


func _on_picker_empty_pressed() -> void:
	if _equipment == null:
		return
	_equipment.call("equip_to_index", _picker_slot, _picker_index, null)
	picker.visible = false
	_refresh_equipment_view()


func _on_picker_cancel_pressed() -> void:
	picker.visible = false


func _on_unequip_all_pressed() -> void:
	if _equipment == null:
		return
	# With both hands empty the animator switches to the fists set.
	_equipment.call("unequip_all")
	_refresh_equipment_view()


# ---------- Input actions ----------

# Safety net, same pattern as EquipmentController._ensure_input_actions:
# the actions normally live in project.godot (I / Tab); register them at
# runtime too so a lost project file can't break the menu.
func _ensure_input_actions() -> void:
	_ensure_key_action(&"toggle_inventory", KEY_I)
	_ensure_key_action(&"toggle_equipment", KEY_TAB)


func _ensure_key_action(action: StringName, keycode: Key) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action, 0.2)
	var event := InputEventKey.new()
	event.keycode = keycode
	InputMap.action_add_event(action, event)
