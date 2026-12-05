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
# The lists are fixed-size banks, not growable stacks:
# two right-hand slots, two left-hand slots and ten
# item slots. Empty entries are null, so the equipment
# menu can draw the whole loadout and the player can
# slot an item into a specific position. The wheel
# skips empty slots.
#
# Emits slot_changed(slot, item) whenever a slot's
# active item changes. The HUD listens; the visual
# controller spawns held meshes.
# ==================================================

signal slot_changed(slot: StringName, item: Resource)

const RIGHT_SLOT_COUNT: int = 2
const LEFT_SLOT_COUNT: int = 2
const SPELL_SLOT_COUNT: int = 3
const CONSUMABLE_SLOT_COUNT: int = 10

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
	_ensure_slot_layout()
	_emit_current_state()


# ---------- Active item queries ----------

func get_active_right() -> EquipmentData:
	return _active_at(right_slots, right_index) as EquipmentData


func get_active_left() -> EquipmentData:
	return _active_at(left_slots, left_index) as EquipmentData


func get_active_spell() -> SpellData:
	return _active_at(spell_slots, spell_index) as SpellData


func get_active_consumable() -> ConsumableData:
	return _active_at(consumable_slots, consumable_index) as ConsumableData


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


## Slot position the active item actually resolves to. -1 when the bank
## has no filled slot at all.
func get_active_index(slot: StringName) -> int:
	match slot:
		&"right":
			return _resolved_index(right_slots, right_index)
		&"left":
			return _resolved_index(left_slots, left_index)
		&"spell":
			return _resolved_index(spell_slots, spell_index)
		&"consumable":
			return _resolved_index(consumable_slots, consumable_index)
	return -1


## Live slot bank for the equipment menu.
func get_slot_array(slot: StringName) -> Array:
	match slot:
		&"right":
			return right_slots
		&"left":
			return left_slots
		&"spell":
			return spell_slots
		&"consumable":
			return consumable_slots
	return []


func get_slot_count(slot: StringName) -> int:
	match slot:
		&"right":
			return right_slots.size()
		&"left":
			return left_slots.size()
		&"spell":
			return spell_slots.size()
		&"consumable":
			return consumable_slots.size()
	return 0


# ---------- Cycling ----------

func cycle_right() -> void:
	right_index = _next_filled(right_slots, right_index)
	slot_changed.emit(&"right", get_active_right())


func cycle_left() -> void:
	left_index = _next_filled(left_slots, left_index)
	slot_changed.emit(&"left", get_active_left())


func cycle_spell() -> void:
	spell_index = _next_filled(spell_slots, spell_index)
	slot_changed.emit(&"spell", get_active_spell())


func cycle_consumable() -> void:
	consumable_index = _next_filled(consumable_slots, consumable_index)
	slot_changed.emit(&"consumable", get_active_consumable())


# ---------- Equipping ----------

## Puts an item into the active slot of its category and emits
## slot_changed — the same signal the wheel cycling emits — so the
## HUD, the held-mesh visual controller and the SwapShot animation
## all react through the path they already know. Category guards
## keep the typed slot arrays type-safe.
##
## Equipping into an empty first slot fills it; otherwise the currently
## active slot is replaced, so "Equip" from the inventory keeps the old
## one-item-per-category behaviour.
func equip_to_slot(slot: StringName, item: Resource) -> void:
	match slot:
		&"right":
			if item is EquipmentData:
				right_index = _first_free_or(right_slots, right_index)
				_equip_at(right_slots, right_index, item)
				slot_changed.emit(&"right", get_active_right())
		&"left":
			if item is EquipmentData:
				left_index = _first_free_or(left_slots, left_index)
				_equip_at(left_slots, left_index, item)
				slot_changed.emit(&"left", get_active_left())
		&"spell":
			if item is SpellData:
				spell_index = _first_free_or(spell_slots, spell_index)
				_equip_at(spell_slots, spell_index, item)
				slot_changed.emit(&"spell", get_active_spell())
		&"consumable":
			if item is ConsumableData:
				consumable_index = _first_free_or(consumable_slots, consumable_index)
				_equip_at(consumable_slots, consumable_index, item)
				slot_changed.emit(&"consumable", get_active_consumable())


## Puts an item into one exact slot of the equipment menu. `item` may be
## null to clear the slot. The equipped slot becomes the active one, so
## the HUD and the held mesh follow what was just chosen.
func equip_to_index(slot: StringName, index: int, item: Resource) -> void:
	match slot:
		&"right":
			if item == null or item is EquipmentData:
				_equip_at(right_slots, index, item)
				right_index = _active_index_after(right_slots, index)
				slot_changed.emit(&"right", get_active_right())
		&"left":
			if item == null or item is EquipmentData:
				_equip_at(left_slots, index, item)
				left_index = _active_index_after(left_slots, index)
				slot_changed.emit(&"left", get_active_left())
		&"spell":
			if item == null or item is SpellData:
				_equip_at(spell_slots, index, item)
				spell_index = _active_index_after(spell_slots, index)
				slot_changed.emit(&"spell", get_active_spell())
		&"consumable":
			if item == null or item is ConsumableData:
				_equip_at(consumable_slots, index, item)
				consumable_index = _active_index_after(consumable_slots, index)
				slot_changed.emit(&"consumable", get_active_consumable())


## Empties every bank. With no weapon in either hand the visual
## controller falls back to the unarmed (fists) animation style.
func unequip_all() -> void:
	for i in right_slots.size():
		right_slots[i] = null
	for i in left_slots.size():
		left_slots[i] = null
	for i in spell_slots.size():
		spell_slots[i] = null
	for i in consumable_slots.size():
		consumable_slots[i] = null

	right_index = 0
	left_index = 0
	spell_index = 0
	consumable_index = 0

	_emit_current_state()


## Removes every reference to an item (used when the item leaves the
## inventory). Returns true when something was unequipped.
func unequip_item(item: Resource) -> bool:
	if item == null:
		return false

	var changed := false
	for i in right_slots.size():
		if right_slots[i] == item:
			right_slots[i] = null
			changed = true
	for i in left_slots.size():
		if left_slots[i] == item:
			left_slots[i] = null
			changed = true
	for i in spell_slots.size():
		if spell_slots[i] == item:
			spell_slots[i] = null
			changed = true
	for i in consumable_slots.size():
		if consumable_slots[i] == item:
			consumable_slots[i] = null
			changed = true

	if changed:
		right_index = _resolved_index(right_slots, right_index)
		left_index = _resolved_index(left_slots, left_index)
		spell_index = _resolved_index(spell_slots, spell_index)
		consumable_index = _resolved_index(consumable_slots, consumable_index)
		if right_index < 0:
			right_index = 0
		if left_index < 0:
			left_index = 0
		if spell_index < 0:
			spell_index = 0
		if consumable_index < 0:
			consumable_index = 0
		_emit_current_state()

	return changed


## Drops equipment that is no longer in the inventory. `owns` receives an
## item and returns true when the player still carries it.
func prune_unowned(owns: Callable) -> void:
	var changed := false
	for slots in [right_slots, left_slots, spell_slots, consumable_slots]:
		for i in slots.size():
			if slots[i] != null and not bool(owns.call(slots[i])):
				slots[i] = null
				changed = true

	if changed:
		right_index = maxi(_resolved_index(right_slots, right_index), 0)
		left_index = maxi(_resolved_index(left_slots, left_index), 0)
		spell_index = maxi(_resolved_index(spell_slots, spell_index), 0)
		consumable_index = maxi(_resolved_index(consumable_slots, consumable_index), 0)
		_emit_current_state()


func is_equipped(item: Resource) -> bool:
	if item == null:
		return false
	# Compare element by element: Array.has() on a typed bank rejects an
	# object of another item category, even though the answer is "no".
	for slots in [right_slots, left_slots, spell_slots, consumable_slots]:
		for i in slots.size():
			if slots[i] == item:
				return true
	return false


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

## Pads the exported banks out to their fixed sizes. Scenes may define
## fewer (or more) entries than the menu shows; the menu always gets the
## full grid, with null for empty slots.
func _ensure_slot_layout() -> void:
	right_slots.resize(RIGHT_SLOT_COUNT)
	left_slots.resize(LEFT_SLOT_COUNT)
	spell_slots.resize(SPELL_SLOT_COUNT)
	consumable_slots.resize(CONSUMABLE_SLOT_COUNT)

	right_index = maxi(_resolved_index(right_slots, right_index), 0)
	left_index = maxi(_resolved_index(left_slots, left_index), 0)
	spell_index = maxi(_resolved_index(spell_slots, spell_index), 0)
	consumable_index = maxi(_resolved_index(consumable_slots, consumable_index), 0)


func _active_at(slots: Array, index: int) -> Resource:
	var resolved := _resolved_index(slots, index)
	return null if resolved < 0 else slots[resolved] as Resource


## Filled slot the index should point at: the index itself when filled,
## otherwise the next filled slot after it.
func _resolved_index(slots: Array, index: int) -> int:
	if slots.is_empty():
		return -1
	var count := slots.size()
	var start := posmod(index, count)
	for offset in count:
		var i := (start + offset) % count
		if slots[i] != null:
			return i
	return -1


func _next_filled(slots: Array, index: int) -> int:
	if slots.is_empty():
		return index
	var count := slots.size()
	var start := posmod(index, count)
	for offset in range(1, count + 1):
		var i := (start + offset) % count
		if slots[i] != null:
			return i
	return start


## First empty slot at or after the current one, so Equip fills a free
## hand before replacing what is already there.
func _first_free_or(slots: Array, index: int) -> int:
	if slots.is_empty():
		return 0
	var count := slots.size()
	var start := posmod(index, count)
	for offset in count:
		var i := (start + offset) % count
		if slots[i] == null:
			return i
	return maxi(_resolved_index(slots, index), 0)


func _equip_at(slots: Array, index: int, item: Resource) -> void:
	if slots.is_empty():
		return
	slots[posmod(index, slots.size())] = item


func _clamped_index(slots: Array, index: int) -> int:
	if slots.is_empty():
		return 0
	return posmod(index, slots.size())


## Index to keep active after writing one slot: the written slot when it
## still holds something, otherwise the next filled slot.
func _active_index_after(slots: Array, index: int) -> int:
	var resolved := _resolved_index(slots, index)
	return resolved if resolved >= 0 else _clamped_index(slots, index)


func _emit_current_state() -> void:
	slot_changed.emit(&"right", get_active_right())
	slot_changed.emit(&"left", get_active_left())
	slot_changed.emit(&"spell", get_active_spell())
	slot_changed.emit(&"consumable", get_active_consumable())


# ---------- Save / load ----------

## One resource path per slot (empty when the slot is null), plus the
## active position in each bank.
func snapshot_state() -> Dictionary:
	return {
		"right": _slot_paths(right_slots),
		"left": _slot_paths(left_slots),
		"spell": _slot_paths(spell_slots),
		"consumable": _slot_paths(consumable_slots),
		"indices": {
			"right": right_index,
			"left": left_index,
			"spell": spell_index,
			"consumable": consumable_index,
		},
	}


## Replaces the banks from snapshot_state() data and refreshes the held
## meshes / HUD through the normal slot_changed signal.
func restore_state(data: Dictionary) -> void:
	_restore_bank(right_slots, data.get("right", []), RIGHT_SLOT_COUNT)
	_restore_bank(left_slots, data.get("left", []), LEFT_SLOT_COUNT)
	_restore_bank(spell_slots, data.get("spell", []), SPELL_SLOT_COUNT)
	_restore_bank(consumable_slots, data.get("consumable", []), CONSUMABLE_SLOT_COUNT)

	var indices: Variant = data.get("indices", {})
	if indices is Dictionary:
		right_index = int(indices.get("right", 0))
		left_index = int(indices.get("left", 0))
		spell_index = int(indices.get("spell", 0))
		consumable_index = int(indices.get("consumable", 0))

	_ensure_slot_layout()
	_emit_current_state()


func _slot_paths(slots: Array) -> Array:
	var paths: Array = []
	for item in slots:
		if item is Resource and not item.resource_path.is_empty():
			paths.append(item.resource_path)
		else:
			paths.append("")
	return paths


func _as_array(value: Variant) -> Array:
	if value is Array:
		return value
	return []


func _restore_bank(slots: Array, value: Variant, count: int) -> void:
	slots.resize(count)
	for i in count:
		slots[i] = null

	if not (value is Array):
		return

	var paths := _as_array(value)
	for i in mini(count, paths.size()):
		var path := String(paths[i])
		if path.is_empty() or not ResourceLoader.exists(path):
			continue
		slots[i] = load(path)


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
