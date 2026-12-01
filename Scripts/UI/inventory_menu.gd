extends CanvasLayer

# ==================================================
# INVENTORY MENU
#
# Two views in one full-screen overlay:
#
#   Items      (I)   everything the player owns, in
#                    a grid with a detail panel
#   Equipment  (Tab) the loadout — magic on top, the
#                    two hands, and the item slots with
#                    the Well Bottle
#
# I opens on the items view and closes the menu.
# Tab opens on the equipment view and toggles back to
# items while open. Escape closes. The node runs at
# PROCESS_MODE_ALWAYS (set in the scene) so it keeps
# receiving input while the tree is paused.
#
# The equipment view is a placeholder layout: it reads
# the quick slots EquipmentController already owns, but
# changing slots from here (and Well Bottle charges /
# healing) is not wired yet.
# ==================================================

const ITEM_CELL := preload("res://Scenes/UI/ItemCell.tscn")
const EQUIP_SLOT := preload("res://Scenes/UI/EquipmentSlot.tscn")

const SPELL_SLOT_COUNT := 3
const ITEM_SLOT_COUNT := 3
const WELL_BOTTLE_ID := &"well_bottle"
## Placeholder charge count until wells refill the bottle.
const WELL_BOTTLE_CHARGES := 3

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

@onready var magic_row: HBoxContainer = $Root/Frame/Margin/VBox/Content/EquipmentView/TopRow/MagicBlock/MagicRow
@onready var hands_row: HBoxContainer = $Root/Frame/Margin/VBox/Content/EquipmentView/TopRow/HandsBlock/HandsRow
@onready var items_row: HBoxContainer = $Root/Frame/Margin/VBox/Content/EquipmentView/ItemsBlock/ItemsRow

var _open: bool = false
var _view: StringName = &"items"
var _inventory: Node = null
var _equipment: Node = null
var _selected: Resource = null

## Mouse mode from before the menu opened, handed back on close.
var _saved_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_CAPTURED


func _ready() -> void:
	# Hidden until asked for; pausing is only ever driven
	# by open()/close(), never by visibility.
	visible = false
	_ensure_input_actions()

	_inventory = get_node_or_null(inventory_path)
	_equipment = get_node_or_null(equipment_path)

	items_tab.pressed.connect(_set_view.bind(&"items"))
	equipment_tab.pressed.connect(_set_view.bind(&"equipment"))
	equip_button.pressed.connect(_on_equip_pressed)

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
		get_viewport().set_input_as_handled()
		close()


# ---------- Open / close ----------

func open(view: StringName = &"items") -> void:
	_open = true
	visible = true
	get_tree().paused = true
	# The player camera captures the cursor during play; every menu
	# that expects clicking releases it while open.
	_saved_mouse_mode = Input.mouse_mode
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
	get_tree().paused = false

	Input.mouse_mode = _saved_mouse_mode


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
		return
	if "icon" in item:
		detail_icon.texture = item.get("icon") as Texture2D
	if "display_name" in item:
		detail_name.text = str(item.get("display_name"))
	if "description" in item:
		detail_desc.text = str(item.get("description"))
	_update_stats(item)
	equip_button.disabled = _slot_for_item(item) == &""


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
	_equipment.equip_to_slot(slot, _selected)
	# Stay open: players often equip several things in a row.
	_refresh_equipment_view()


func _slot_for_item(item: Resource) -> StringName:
	# The item's type decides which quick slot receives it.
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
	_clear_row(magic_row)
	_clear_row(hands_row)
	_clear_row(items_row)

	var spells: Array = []
	var consumables: Array = []
	var right_slots: Array = []
	var left_slots: Array = []
	var spell_index := 0
	var consumable_index := 0
	var right_index := 0
	var left_index := 0

	if _equipment != null:
		spells = _slot_array(&"spell_slots")
		consumables = _slot_array(&"consumable_slots")
		right_slots = _slot_array(&"right_slots")
		left_slots = _slot_array(&"left_slots")
		spell_index = int(_equipment.get("spell_index"))
		consumable_index = int(_equipment.get("consumable_index"))
		right_index = int(_equipment.get("right_index"))
		left_index = int(_equipment.get("left_index"))

	# Magic (the top slot): show the spell bank, active one marked.
	for i in SPELL_SLOT_COUNT:
		var spell: Resource = spells[i] if i < spells.size() else null
		var sub := "empty" if spell == null else "FP %s" % spell.get("fp_cost")
		_add_slot(magic_row, "Spell %d" % (i + 1), spell, sub, spell != null and i == spell_index)

	# Hands: the active item in each hand plus which slot it sits in.
	_add_slot(
		hands_row, "Right Hand", _active(right_slots, right_index),
		_hand_sub(_active(right_slots, right_index), right_index, right_slots.size())
	)
	_add_slot(
		hands_row, "Left Hand", _active(left_slots, left_index),
		_hand_sub(_active(left_slots, left_index), left_index, left_slots.size())
	)

	# Items: the Well Bottle always holds the first slot, then the
	# consumable bank behind it.
	var bottle := _find_item(WELL_BOTTLE_ID)
	_add_slot(
		items_row, "Item 1", bottle,
		"Charges %d / %d  ·  restores HP" % [WELL_BOTTLE_CHARGES, WELL_BOTTLE_CHARGES],
		false, "Well Bottle"
	)
	for i in ITEM_SLOT_COUNT - 1:
		var consumable: Resource = consumables[i] if i < consumables.size() else null
		_add_slot(
			items_row, "Item %d" % (i + 2), consumable,
			_consumable_sub(consumable),
			consumable != null and i == consumable_index
		)


func _slot_array(property: StringName) -> Array:
	if _equipment == null:
		return []
	var slots = _equipment.get(property)
	return slots if slots is Array else []


func _active(slots: Array, index: int) -> Resource:
	if slots.is_empty():
		return null
	return slots[index % slots.size()] as Resource


func _hand_sub(item: Resource, index: int, count: int) -> String:
	if item == null:
		return "empty"
	return "%s  ·  %d / %d" % [_item_kind(item), index % maxi(count, 1) + 1, count]


func _consumable_sub(item: Resource) -> String:
	if item == null:
		return "empty"
	if item is ConsumableData:
		return "x%s  ·  restores %s HP" % [item.max_stack, item.effect_value]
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


func _find_item(id: StringName) -> Resource:
	if _inventory == null:
		return null
	for entry in _inventory.entries:
		if entry.item != null and "id" in entry.item and entry.item.get("id") == id:
			return entry.item
	return null


func _add_slot(
	row: HBoxContainer,
	slot_name: String,
	item: Resource,
	sub: String,
	active: bool = false,
	fallback_name: String = ""
) -> void:
	var card := EQUIP_SLOT.instantiate()
	row.add_child(card)
	card.setup(slot_name, item, sub, active, fallback_name)


func _clear_row(row: HBoxContainer) -> void:
	for child in row.get_children():
		row.remove_child(child)
		child.queue_free()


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
