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

const ITEM_PICKUP_SCENE := preload("res://Scenes/Items/ItemPickup.tscn")

## One stack: an item and how many the player carries.
class Entry:
	var item: Resource
	var count: int

	func _init(p_item: Resource, p_count: int = 1) -> void:
		item = p_item
		count = p_count


## Items the player starts with (set in player.tscn).
@export var starting_items: Array = []

## Pearls the player starts with. Merchants read and spend them.
@export var starting_pearls: int = 500

var entries: Array[Entry] = []
var pearls: int = 0


func _ready() -> void:
	pearls = maxi(starting_pearls, 0)
	for item in starting_items:
		if item != null:
			entries.append(Entry.new(item))
	changed.emit()


## Everything a save file needs: the purse and one resource path per
## stack. Runtime-created resources without a path are skipped.
func snapshot_state() -> Dictionary:
	var items: Array = []
	for entry in entries:
		if entry.item == null or entry.item.resource_path.is_empty():
			continue
		items.append({
			"path": entry.item.resource_path,
			"count": entry.count,
		})
	return {"pearls": pearls, "items": items}


## Replaces the whole inventory from snapshot_state() data.
func restore_state(data: Dictionary) -> void:
	entries.clear()
	pearls = maxi(0, int(data.get("pearls", 0)))

	var stacks: Variant = data.get("items", [])
	if stacks is Array:
		for stack in stacks:
			if not (stack is Dictionary):
				continue
			var path := String(stack.get("path", ""))
			if path.is_empty() or not ResourceLoader.exists(path):
				continue
			var item := load(path)
			if item != null:
				entries.append(Entry.new(item, maxi(1, int(stack.get("count", 1)))))

	changed.emit()


## Takes `amount` pearls if the player can afford them. Returns false
## and leaves the purse alone otherwise.
func spend_pearls(amount: int) -> bool:
	if amount <= 0:
		return true
	if pearls < amount:
		return false
	pearls -= amount
	changed.emit()
	return true


func add_pearls(amount: int) -> void:
	if amount <= 0:
		return
	pearls += amount
	changed.emit()


func get_entry(item: Resource) -> Entry:
	for entry in entries:
		if entry.item == item:
			return entry
	return null


func get_count(item: Resource) -> int:
	var entry := get_entry(item)
	return entry.count if entry != null else 0


func owns(item: Resource) -> bool:
	return item != null and get_entry(item) != null


## Adds to an existing stack or starts a new one. Returns false only when
## there is nothing to add.
func add_item(item: Resource, count: int = 1) -> bool:
	if item == null or count <= 0:
		return false

	var entry := get_entry(item)
	if entry != null:
		entry.count += count
	else:
		entries.append(Entry.new(item, count))

	changed.emit()
	return true


## Takes items out of the inventory without dropping them into the
## world. Used by merchants when they buy from the player. Returns true
## when the inventory actually lost something.
func remove_item(item: Resource, count: int = 1) -> bool:
	if item == null or count <= 0:
		return false

	var entry := get_entry(item)
	if entry == null:
		return false

	if count >= entry.count:
		entries.erase(entry)
	else:
		entry.count -= count

	changed.emit()
	return true


## Drops one unit of an item (the whole stack when `count` is omitted or
## <= 0), and leaves the dropped stack as a world pickup. Returns true
## when the inventory actually lost something.
func drop_item(item: Resource, count: int = -1) -> bool:
	var entry := get_entry(item)
	if entry == null:
		return false

	var dropped := entry.count
	if count > 0 and count < entry.count:
		entry.count -= count
		dropped = count
	else:
		entries.erase(entry)

	changed.emit()
	_spawn_pickup(item, dropped)
	return true


## Places the dropped stack just in front of the player, grounded with a
## short ray so it sits on the floor instead of hovering at chest height.
func _spawn_pickup(item: Resource, count: int) -> void:
	var world := get_tree().current_scene if is_inside_tree() else null
	if world == null and is_inside_tree():
		world = get_tree().root
	if world == null:
		return

	var pickup := ITEM_PICKUP_SCENE.instantiate() as PickupZone
	pickup.item = item
	pickup.quantity = maxi(count, 1)
	world.add_child(pickup)

	var body := get_parent() as Node3D
	if body == null:
		return

	# The capsule root does not turn; the Model node carries the facing.
	var model := body.get_node_or_null(^"Model") as Node3D
	var forward := -(model.global_basis.z if model != null else body.global_basis.z)
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		forward = Vector3.FORWARD

	var target := body.global_position + forward.normalized() * 1.0

	var space := body.get_world_3d().direct_space_state
	if space != null:
		var query := PhysicsRayQueryParameters3D.create(
			target + Vector3.UP * 1.5,
			target + Vector3.DOWN * 3.0,
			1
		)
		query.exclude = [body.get_rid()]
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			target = hit.position

	pickup.global_position = target
