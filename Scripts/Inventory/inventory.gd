class_name Inventory
extends Node

# ==================================================
# INVENTORY
#
# The player's item stacks. v1: a flat list of every
# item the player owns, seeded from starting_items in
# player.tscn. The menu reads entries to draw the grid;
# equipping writes into EquipmentController's slot
# arrays — the controller owns quick-slot state, this
# node only owns ownership and counts.
#
# SpellData doesn't extend ItemData (pre-existing
# design), so entries hold plain Resources and
# consumers duck-type the common fields
# (display_name / icon) the same way EquipmentHUD
# already does.
# ==================================================

signal changed

## One stack: an item and how many the player carries.
class Entry:
	var item: Resource
	var count: int

	func _init(p_item: Resource, p_count: int = 1) -> void:
		item = p_item
		count = p_count


## Items the player starts with (set in player.tscn).
@export var starting_items: Array = []

var entries: Array[Entry] = []


func _ready() -> void:
	for item in starting_items:
		if item != null:
			entries.append(Entry.new(item))
	changed.emit()


func get_entry(item: Resource) -> Entry:
	for entry in entries:
		if entry.item == item:
			return entry
	return null


func get_count(item: Resource) -> int:
	var entry := get_entry(item)
	return entry.count if entry != null else 0
