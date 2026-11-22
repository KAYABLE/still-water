class_name EquipmentController
extends Node

# ==================================================
# EQUIPMENT CONTROLLER
#
# Owns the four quick-slot item lists and the scroll
# wheel input that cycles each one:
#
#   scroll up          -> spell (top slot)
#   scroll down        -> consumable (bottom slot)
#   shift + scroll up  -> right hand / weapon (right slot)
#   shift + scroll down-> left hand / shield (left slot)
#
# Horizontal wheel (tilt / trackpad) also cycles the
# hand slots: wheel-right = right, wheel-left = left.
# Shift variants are checked first, with exact modifier
# matching, so one event can never cycle two slots.
#
# Emits slot_changed(slot, item) whenever a slot's
# active item changes. The HUD listens; the visual
# controller spawns held meshes.
# ==================================================

signal slot_changed(slot: StringName, item: Resource)

@export_group("Slots")
@export var right_slots: Array[EquipmentData] = []
@export var left_slots: Array[EquipmentData] = []
@export var spell_slots: Array[SpellData] = []
@export var consumable_slots: Array[ConsumableData] = []

var right_index: int = 0
var left_index: int = 0
var spell_index: int = 0
var consumable_index: int = 0


func _ready() -> void:
	_ensure_input_actions()
	_emit_current_state()


# ---------- Active item queries ----------

func get_active_right() -> EquipmentData:
	if right_slots.is_empty():
		return null
	return right_slots[right_index % right_slots.size()]


func get_active_left() -> EquipmentData:
	if left_slots.is_empty():
		return null
	return left_slots[left_index % left_slots.size()]


func get_active_spell() -> SpellData:
	if spell_slots.is_empty():
		return null
	return spell_slots[spell_index % spell_slots.size()]


func get_active_consumable() -> ConsumableData:
	if consumable_slots.is_empty():
		return null
	return consumable_slots[consumable_index % consumable_slots.size()]


func get_active_item(slot: StringName) -> Resource:
	match slot:
		&"right":
			return get_active_right()
		&"left":
			return get_active_left()
		&"spell":
			return get_active_spell()
		&"consumable":
			return get_active_consumable()
	return null


# ---------- Cycling ----------

func cycle_right() -> void:
	if right_slots.is_empty():
		return
	right_index = (right_index + 1) % right_slots.size()
	slot_changed.emit(&"right", get_active_right())


func cycle_left() -> void:
	if left_slots.is_empty():
		return
	left_index = (left_index + 1) % left_slots.size()
	slot_changed.emit(&"left", get_active_left())


func cycle_spell() -> void:
	if spell_slots.is_empty():
		return
	spell_index = (spell_index + 1) % spell_slots.size()
	slot_changed.emit(&"spell", get_active_spell())


func cycle_consumable() -> void:
	if consumable_slots.is_empty():
		return
	consumable_index = (consumable_index + 1) % consumable_slots.size()
	slot_changed.emit(&"consumable", get_active_consumable())


# ---------- Equipping ----------

## Puts an item into the active slot of its category and emits
## slot_changed — the same signal the wheel cycling emits — so the
## HUD, the held-mesh visual controller and the SwapShot animation
## all react through the path they already know. Category guards
## keep the typed slot arrays type-safe.
func equip_to_slot(slot: StringName, item: Resource) -> void:
	match slot:
		&"right":
			if item is EquipmentData:
				if right_slots.is_empty():
					right_slots.append(item)
				else:
					right_slots[right_index % right_slots.size()] = item
				slot_changed.emit(&"right", get_active_right())
		&"left":
			if item is EquipmentData:
				if left_slots.is_empty():
					left_slots.append(item)
				else:
					left_slots[left_index % left_slots.size()] = item
				slot_changed.emit(&"left", get_active_left())
		&"spell":
			if item is SpellData:
				if spell_slots.is_empty():
					spell_slots.append(item)
				else:
					spell_slots[spell_index % spell_slots.size()] = item
				slot_changed.emit(&"spell", get_active_spell())
		&"consumable":
			if item is ConsumableData:
				if consumable_slots.is_empty():
					consumable_slots.append(item)
				else:
					consumable_slots[consumable_index % consumable_slots.size()] = item
				slot_changed.emit(&"consumable", get_active_consumable())


# ---------- Input ----------

func _unhandled_input(event: InputEvent) -> void:
	if event.is_echo():
		return
	# Shift variants first, with exact modifier matching: a shift+wheel-up
	# must cycle the weapon only, never also the spell.
	if event.is_action_pressed(&"right_item", false, true):
		cycle_right()
	elif event.is_action_pressed(&"left_item", false, true):
		cycle_left()
	elif event.is_action_pressed(&"up_item", false, true):
		cycle_spell()
	elif event.is_action_pressed(&"down_item", false, true):
		cycle_consumable()


# ---------- Helpers ----------

func _emit_current_state() -> void:
	slot_changed.emit(&"right", get_active_right())
	slot_changed.emit(&"left", get_active_left())
	slot_changed.emit(&"spell", get_active_spell())
	slot_changed.emit(&"consumable", get_active_consumable())


# Safety net: the four wheel actions normally live in project.godot.
# If they are missing at runtime (e.g. the project file lost them),
# register them here so cycling keeps working either way.
func _ensure_input_actions() -> void:
	_register_wheel_action(&"up_item", [
		[MOUSE_BUTTON_WHEEL_UP, false],
	])
	_register_wheel_action(&"down_item", [
		[MOUSE_BUTTON_WHEEL_DOWN, false],
	])
	_register_wheel_action(&"right_item", [
		[MOUSE_BUTTON_WHEEL_UP, true],
		[MOUSE_BUTTON_WHEEL_RIGHT, false],
		[MOUSE_BUTTON_WHEEL_LEFT, true],
	])
	_register_wheel_action(&"left_item", [
		[MOUSE_BUTTON_WHEEL_DOWN, true],
		[MOUSE_BUTTON_WHEEL_LEFT, false],
		[MOUSE_BUTTON_WHEEL_RIGHT, true],
	])


func _register_wheel_action(action: StringName, events: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action, 0.2)
	for spec in events:
		var event := InputEventMouseButton.new()
		event.button_index = spec[0]
		event.shift_pressed = spec[1]
		InputMap.action_add_event(action, event)
