class_name EquipmentVisualController
extends Node

# ==================================================
# EQUIPMENT VISUAL CONTROLLER
#
# Spawns the held mesh of the active right-hand (weapon)
# and left-hand (shield) item into the hand sockets and
# frees it when the slot changes. Spells and consumables
# have no held mesh.
#
# The right-hand slot also drives the weapon animation style:
# the equipped item's WeaponAnimationStyle (or the preset for
# its wepmotion category) is handed to PlayerAnimator, which
# rebuilds its tree around that class's clips.
#
# The hand sockets (Marker3D children of the hand bone
# attachments) carry the grip transform, so spawned
# scenes are placed at identity.
#
# CombatController and PlayerDefense resolve the current
# weapon/shield through get_current_right_mesh() /
# get_current_left_mesh() instead of fixed node paths.
# ==================================================

@export var controller_path: NodePath = ^"../EquipmentController"
@export var right_socket_path: NodePath = ^"../Model/UAL1_Standard/Armature/GeneralSkeleton/RightHandAttachment/RightHandSocket"
@export var left_socket_path: NodePath = ^"../Model/UAL1_Standard/Armature/GeneralSkeleton/LeftHandAttachment/LeftHandSocket"
@export var animator_path: NodePath = ^"../Animator"

var _controller: Node = null
var _animator: PlayerAnimator = null
var _right_socket: Node3D = null
var _left_socket: Node3D = null
var _right_mesh: Node3D = null
var _left_mesh: Node3D = null
var _right_item: EquipmentData = null
var _left_item: EquipmentData = null
var _style_applied: bool = false

## DS1 wepmotion category for unarmed. With no weapon in the right hand
## the animator is rebuilt around the fist clips, so an empty loadout
## fights with punches instead of swinging a phantom sword.
const FISTS_STYLE_CATEGORY: int = 42


func _ready() -> void:
	_controller = get_node_or_null(controller_path)
	_animator = get_node_or_null(animator_path) as PlayerAnimator
	_right_socket = get_node_or_null(right_socket_path)
	_left_socket = get_node_or_null(left_socket_path)

	if _controller != null and _controller.has_signal("slot_changed"):
		_controller.slot_changed.connect(_on_slot_changed)

	# The controller readies first and already emitted its initial state
	# before we connected, so pull the current items directly.
	if _controller != null:
		_equip_right(_controller.get_active_right())
		_equip_left(_controller.get_active_left())
	else:
		_apply_weapon_style(null)


## Current right-hand mesh (the weapon). Used by CombatController
## to resolve whatever weapon is equipped right now.
func get_current_right_mesh() -> Node:
	return _right_mesh if is_instance_valid(_right_mesh) else null


## Current left-hand mesh (the shield). Used by PlayerDefense.
func get_current_left_mesh() -> Node:
	return _left_mesh if is_instance_valid(_left_mesh) else null


func _on_slot_changed(slot: StringName, item: Resource) -> void:
	match slot:
		&"right":
			_equip_right(item as EquipmentData)
		&"left":
			_equip_left(item as EquipmentData)
		# &"spell" and &"consumable" have no held mesh.


func _equip_right(item: EquipmentData) -> void:
	if (
		_style_applied
		and item == _right_item
		and (item == null or is_instance_valid(_right_mesh))
	):
		return
	_free_right()
	_right_item = item
	_right_mesh = _spawn(item, _right_socket)
	_apply_weapon_style(item)


func _equip_left(item: EquipmentData) -> void:
	if item == _left_item and (item == null or is_instance_valid(_left_mesh)):
		return
	_free_left()
	_left_item = item
	_left_mesh = _spawn(item, _left_socket)


func _free_right() -> void:
	if is_instance_valid(_right_mesh):
		_right_mesh.queue_free()
	_right_mesh = null


func _free_left() -> void:
	if is_instance_valid(_left_mesh):
		_left_mesh.queue_free()
	_left_mesh = null


func _spawn(item: EquipmentData, socket: Node3D) -> Node3D:
	if item == null or item.mesh_scene == null or socket == null:
		return null
	var instance := item.mesh_scene.instantiate()
	var mesh := instance as Node3D
	if mesh == null:
		if instance != null:
			instance.free()
		push_warning("EquipmentVisualController: mesh_scene root is not a Node3D")
		return null
	# The socket already carries the grip transform, so zero the scene's
	# own root offset instead of letting the two stack.
	mesh.transform = Transform3D.IDENTITY
	socket.add_child(mesh)
	return mesh


# ---------- Weapon animation style ----------

## Hands the equipped item's animation style to the animator, which
## rebuilds its graph around that class's idle / walk / jog / run /
## attack / block clips. Any weapon class works because the style is
## derived from the DS1 wepmotion category when no explicit style is set.
## An empty right hand falls back to the unarmed (fists) style.
func _apply_weapon_style(item: EquipmentData) -> void:
	if _animator == null:
		return

	var style: WeaponAnimationStyle = null
	if item != null:
		style = item.animation_style
		if style == null and item is WeaponData:
			style = WeaponAnimationStyle.for_category((item as WeaponData).wepmotion_category)
		elif style == null and item is ShieldData:
			style = WeaponAnimationStyle.for_category((item as ShieldData).wepmotion_category)

	if style == null:
		style = WeaponAnimationStyle.for_category(FISTS_STYLE_CATEGORY)

	_style_applied = true
	_animator.apply_weapon_style(style)
