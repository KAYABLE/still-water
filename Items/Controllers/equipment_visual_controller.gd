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
# The right-hand slot also drives the weapon animation set:
# swapping the weapon swaps AnimationTree.tree_root to the
# set that EquipmentData.animation_set points at, with the
# live parameter values carried across.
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
@export var animation_tree_path: NodePath = ^"../Model/UAL1_Standard/AnimationTree"

# Every parameter path the player's blend tree exposes. Each weapon set keeps
# identical node names, so these resolve against whichever tree_root is active.
const SHARED_PARAMETERS: Array = [
	"Locomotion/blend_position",
	"ShieldLocomotion/blend_position",
	"ShieldMode/blend_amount",
	"Sword_Idle/blend_amount",
	"HeavySwordTimed/scale",
	"ShieldParryTimed/scale",
	"RollShot/active", "RollShot/internal_active", "RollShot/request",
	"BackstepShot/active", "BackstepShot/internal_active", "BackstepShot/request",
	"Sword_Attack/active", "Sword_Attack/internal_active", "Sword_Attack/request",
	"HeavySwordAttack/active", "HeavySwordAttack/internal_active", "HeavySwordAttack/request",
	"HeavyShieldAttack/active", "HeavyShieldAttack/internal_active", "HeavyShieldAttack/request",
	"ShieldParryShot/active", "ShieldParryShot/internal_active", "ShieldParryShot/request",
	"SwapShot/active", "SwapShot/internal_active", "SwapShot/request",
	"HitReactBlock/active", "HitReactBlock/internal_active", "HitReactBlock/request",
	"HitReactFront/active", "HitReactFront/internal_active", "HitReactFront/request",
	"HitReactBack/active", "HitReactBack/internal_active", "HitReactBack/request",
	"HitReactLeft/active", "HitReactLeft/internal_active", "HitReactLeft/request",
	"HitReactRight/active", "HitReactRight/internal_active", "HitReactRight/request",
	"HitReactGuardBreak/active", "HitReactGuardBreak/internal_active", "HitReactGuardBreak/request",
]

var _controller: Node = null
var _animation_tree: AnimationTree = null
var _right_socket: Node3D = null
var _left_socket: Node3D = null
var _right_mesh: Node3D = null
var _left_mesh: Node3D = null
var _right_item: EquipmentData = null
var _left_item: EquipmentData = null


func _ready() -> void:
	_controller = get_node_or_null(controller_path)
	_animation_tree = get_node_or_null(animation_tree_path) as AnimationTree
	_right_socket = get_node_or_null(right_socket_path)
	_left_socket = get_node_or_null(left_socket_path)

	if _controller != null and _controller.has_signal("slot_changed"):
		_controller.slot_changed.connect(_on_slot_changed)

	# The controller readies first and already emitted its initial state
	# before we connected, so pull the current items directly.
	if _controller != null:
		_equip_right(_controller.get_active_right())
		_equip_left(_controller.get_active_left())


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
	if item == _right_item and (item == null or is_instance_valid(_right_mesh)):
		return
	_free_right()
	_right_item = item
	_right_mesh = _spawn(item, _right_socket)
	_apply_animation_set(item)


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


# ---------- Weapon animation set ----------

## Swaps AnimationTree.tree_root to the right-hand item's animation set.
## Every set uses the same node names, so parameter paths and the one-shot
## names CombatController fires (Sword_Attack, HeavySwordAttack, ...) are
## untouched — only the clips behind SwordAttackAnim / HeavySwordAnim differ.
func _apply_animation_set(item: EquipmentData) -> void:
	if _animation_tree == null:
		return

	var weapon_set: AnimationNodeBlendTree = item.animation_set if item != null else null
	if weapon_set == null or _animation_tree.tree_root == weapon_set:
		return

	# Carry the live values (blend amounts, one-shot states, time scales)
	# across so a swap can't reset shared state mid-action.
	var live: Dictionary = {}
	for parameter in SHARED_PARAMETERS:
		var value: Variant = _animation_tree.get("parameters/" + parameter)
		if value != null:
			live[parameter] = value

	_animation_tree.tree_root = weapon_set

	for parameter in live:
		_animation_tree.set("parameters/" + parameter, live[parameter])

	# Block pose and shield walk clips are rewritten onto whichever tree is
	# active, so push them onto the freshly swapped one.
	var defense := get_node_or_null(^"../PlayerDefense")
	if defense != null and defense.has_method("refresh_block_animations"):
		defense.call("refresh_block_animations")
