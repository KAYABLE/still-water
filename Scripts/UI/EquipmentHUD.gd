extends Control

# ==================================================
# EQUIPMENT HUD
#
# The four quick-slot boxes: right hand (right), left
# hand (left), spell (top), consumable (bottom).
# Icons follow the EquipmentController's slot_changed
# signal; the controller owns all input.
# ==================================================

@export var equipment_controller_path: NodePath

@onready var right_icon: TextureRect = $RightSlot/Icon
@onready var left_icon: TextureRect = $LeftSlot/Icon
@onready var top_icon: TextureRect = $TopSlot/Icon
@onready var bottom_icon: TextureRect = $BottomSlot/Icon
@onready var bottom_count: Label = $BottomSlot/CountLabel
@onready var right_label: Label = $RightSlotName
@onready var left_label: Label = $LeftSlotName

var _controller: Node = null
var _animation_tree: AnimationTree = null
var _initialized: bool = false


func _ready() -> void:
	_controller = _resolve_controller()

	if _controller != null and _controller.has_signal("slot_changed"):
		_controller.slot_changed.connect(_on_slot_changed)

	# Find the player's AnimationTree for swap animation playback.
	var player := get_tree().get_first_node_in_group("player")
	if player != null:
		_animation_tree = player.get_node_or_null("Model/UAL1_Standard/AnimationTree") as AnimationTree

	# The Player readies before this HUD, so the controller's initial
	# emit already happened — pull the current state for the first paint.
	if _controller != null:
		for slot in [&"right", &"left", &"spell", &"consumable"]:
			_on_slot_changed(slot, _controller.get_active_item(slot))

	_initialized = true


func _on_slot_changed(slot: StringName, item: Resource) -> void:
	match slot:
		&"right":
			_set_icon(right_icon, item)
			_set_label(right_label, item)
			if _initialized and _animation_tree != null:
				_animation_tree.set("parameters/SwapShot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
		&"left":
			_set_icon(left_icon, item)
			_set_label(left_label, item)
			if _initialized and _animation_tree != null:
				_animation_tree.set("parameters/SwapShot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
		&"spell":
			_set_icon(top_icon, item)
		&"consumable":
			_set_icon(bottom_icon, item)
			_set_count(item)


func _set_icon(icon_rect: TextureRect, item: Resource) -> void:
	var texture: Texture2D = null
	if item != null and "icon" in item:
		texture = item.get("icon") as Texture2D
	icon_rect.texture = texture


func _set_label(label: Label, item: Resource) -> void:
	if item != null and item.get("display_name") != "":
		label.text = item.get("display_name") as String
	else:
		label.text = "--"


func _set_count(item: Resource) -> void:
	# Real inventory counts come later; show the stack size for now.
	if item != null and "max_stack" in item:
		bottom_count.text = str(item.get("max_stack"))
	else:
		bottom_count.text = ""


func _resolve_controller() -> Node:
	if equipment_controller_path != NodePath():
		var node := get_node_or_null(equipment_controller_path)
		if node != null:
			return node
	# Fallback: find it anywhere in the running scene.
	var scene := get_tree().current_scene
	if scene != null:
		return scene.find_child("EquipmentController", true, false)
	return null
