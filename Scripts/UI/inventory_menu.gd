extends CanvasLayer

# ==================================================
# INVENTORY MENU
#
# Full-screen inventory overlay. Tab toggles it:
# opening shows the menu and pauses the tree, closing
# hides it and unpauses. The node runs at
# PROCESS_MODE_ALWAYS (set in the scene) so it keeps
# receiving input while everything else is paused.
#
# Browsing: category tabs filter the player's
# Inventory entries into a grid of ItemCells; picking
# one fills the detail panel. Equipping writes into
# EquipmentController's slot arrays (the controller
# keeps owning quick-slot state).
#
# The toggle is handled in _input — before GUI focus
# handling — so Tab always reaches us even when a
# button holds focus, and marking it handled stops
# ui_focus_next from also firing.
# ==================================================

const ITEM_CELL := preload("res://Scenes/UI/ItemCell.tscn")

@export var inventory_path: NodePath = ^"../Player/Inventory"
@export var equipment_path: NodePath = ^"../Player/EquipmentController"

@onready var grid: GridContainer = $Root/Frame/Margin/VBox/Body/Scroll/Grid
@onready var detail_icon: TextureRect = $Root/Frame/Margin/VBox/Body/Detail/DetailIcon
@onready var detail_name: Label = $Root/Frame/Margin/VBox/Body/Detail/DetailName
@onready var detail_desc: Label = $Root/Frame/Margin/VBox/Body/Detail/DetailDesc
@onready var detail_stats: Label = $Root/Frame/Margin/VBox/Body/Detail/DetailStats
@onready var equip_button: Button = $Root/Frame/Margin/VBox/Body/Detail/EquipButton

var _open: bool = false
var _inventory: Node = null
var _equipment: Node = null
var _category: StringName = &"weapons"
var _selected: Resource = null


func _ready() -> void:
	# Hidden until the first Tab; pausing is only ever
	# driven by open()/close(), never by visibility.
	visible = false
	_ensure_input_action()

	_inventory = get_node_or_null(inventory_path)
	_equipment = get_node_or_null(equipment_path)

	_connect_tab("TabWeapons", &"weapons")
	_connect_tab("TabShields", &"shields")
	_connect_tab("TabSpells", &"spells")
	_connect_tab("TabConsumables", &"consumables")
	equip_button.pressed.connect(_on_equip_pressed)

	# Paint once so the first open is instant.
	_refresh_grid()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"toggle_inventory"):
		get_viewport().set_input_as_handled()
		toggle()


func toggle() -> void:
	if _open:
		close()
	else:
		open()


func open() -> void:
	if _open:
		return
	_open = true
	visible = true
	get_tree().paused = true
	# Re-read on every open: cheap at this size and picks up
	# items gained since the last visit.
	_refresh_grid()


func close() -> void:
	if not _open:
		return
	_open = false
	visible = false
	get_tree().paused = false


func is_open() -> bool:
	return _open


# ---------- Browsing ----------

func _connect_tab(node_name: String, category: StringName) -> void:
	var button := get_node("Root/Frame/Margin/VBox/Tabs/" + node_name) as Button
	button.pressed.connect(_on_tab_pressed.bind(category))


func _on_tab_pressed(category: StringName) -> void:
	_category = category
	_refresh_grid()


func _refresh_grid() -> void:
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
		if not _matches_category(entry.item):
			continue
		var cell := ITEM_CELL.instantiate()
		grid.add_child(cell)
		cell.setup(entry.item, entry.count)
		cell.pressed.connect(_on_cell_pressed)
		cells.append(cell)

	if not cells.is_empty():
		_select(cells[0].item)


func _matches_category(item: Resource) -> bool:
	match _category:
		&"weapons":
			return item is WeaponData
		&"shields":
			return item is ShieldData
		&"spells":
			return item is SpellData
		&"consumables":
			return item is ConsumableData
	return true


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
	equip_button.disabled = false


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
	var slot := _slot_for_category()
	if slot == &"":
		return
	_equipment.equip_to_slot(slot, _selected)
	# Stay open: players often equip several things in a row.


func _slot_for_category() -> StringName:
	# The active category tab decides which quick slot receives
	# the item.
	match _category:
		&"weapons":
			return &"right"
		&"shields":
			return &"left"
		&"spells":
			return &"spell"
		&"consumables":
			return &"consumable"
	return &""


# Safety net, same pattern as EquipmentController._ensure_input_actions:
# the action normally lives in project.godot (Tab); register it at
# runtime too so a lost project file can't break the menu.
func _ensure_input_action() -> void:
	if InputMap.has_action(&"toggle_inventory"):
		return
	InputMap.add_action(&"toggle_inventory", 0.2)
	var event := InputEventKey.new()
	event.keycode = KEY_TAB
	InputMap.action_add_event(&"toggle_inventory", event)
