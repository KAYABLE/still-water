class_name PickupZone
extends InteractionZone

# ==================================================
# PICKUP ZONE
#
# A dropped item lying in the world. It reuses the
# normal interaction pipeline: the player walks into
# the Area3D, the prompt appears, and pressing the
# interact key returns the whole stack to the shared
# Inventory node.
#
# The visual is built at runtime from the item's icon,
# so weapons, shields, spells and consumables all get
# a readable token on the ground without a separate
# hand-authored mesh per item.
# ==================================================

signal picked_up(item: Resource, quantity: int)

## The item this pickup returns. Set before add_child().
@export var item: Resource

## How many go back into the inventory. Dropped stacks keep their count.
@export var quantity: int = 1

const DEFAULT_PROMPT := "Pick up"
const INVENTORY_NODE := ^"Inventory"


func _ready() -> void:
	_configure_interactable()
	super()
	_build_visual()


func _configure_interactable() -> void:
	# Duplicate: the scene's Interactable is a shared resource, and a
	# pickup's prompt must not rename the prompt of every other pickup.
	if interactable == null:
		interactable = Interactable.new()
	else:
		interactable = interactable.duplicate()

	interactable.type = Interactable.Type.PICKUP
	interactable.one_time = true
	interactable.prompt_text = _prompt_text()


func _prompt_text() -> String:
	var display := _display_name()
	return "Pick up %s" % display if display != "" else DEFAULT_PROMPT


func _display_name() -> String:
	if item == null:
		return ""
	var value: Variant = item.get("display_name")
	return String(value) if value != null else ""


func _build_visual() -> void:
	if item == null:
		return

	var icon: Variant = item.get("icon")
	if icon is Texture2D:
		var sprite := Sprite3D.new()
		sprite.name = "Icon"
		sprite.texture = icon
		sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sprite.shaded = false
		sprite.pixel_size = 0.002
		sprite.position = Vector3(0.0, 0.35, 0.0)
		add_child(sprite)
		return

	# No icon: still leave a small marker so the pickup is visible.
	var marker := MeshInstance3D.new()
	marker.name = "Marker"
	var sphere := SphereMesh.new()
	sphere.radius = 0.1
	sphere.height = 0.2
	marker.mesh = sphere
	marker.position = Vector3(0.0, 0.25, 0.0)
	add_child(marker)


func _execute(interactor: Node) -> void:
	if item == null:
		return

	var inventory := (
		interactor.get_node_or_null(INVENTORY_NODE) if interactor != null else null
	)
	if inventory == null or not inventory.has_method("add_item"):
		push_warning("PickupZone: interactor has no Inventory node.")
		return

	var count := maxi(quantity, 1)
	if not bool(inventory.call("add_item", item, count)):
		return

	picked_up.emit(item, count)
	queue_free()
