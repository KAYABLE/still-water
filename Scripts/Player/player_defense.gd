extends Node

# ==================================================
# PLAYER DEFENSE (SHIELD BLOCK)
#
# Receives hits routed from the player's Hurtbox
# (see Hurtbox.apply_hit -> receive_hit). Decides
# full damage vs. blocked vs. guard break.
# ==================================================

signal block_state_changed(is_blocking: bool)
signal blocked(amount: float)
signal guard_broken

@export var player_path: NodePath = ^".."
@export var health_path: NodePath = ^"../PlayerHealth"
@export var stamina_path: NodePath = ^"../PlayerStamina"
@export var shield_path: NodePath = ^"../Model/UAL1_Standard/Armature/GeneralSkeleton/LeftHandAttachment/TestSheild"
@export var animation_tree_path: NodePath = ^"../Model/UAL1_Standard/AnimationTree"

@export var block_action: StringName = &"leftAttack"
@export var block_arc_deg: float = 120.0
@export var stamina_cost_per_damage: float = 0.8
@export var block_move_speed_multiplier: float = 0.45
@export var guard_break_stagger_time: float = 0.5

@export_group("Parry")
@export var parry_window_duration: float = 0.18
@export var parry_cooldown: float = 0.4

var player: Node3D
var model: Node3D
var health: Node
var stamina: Node
var shield: Node
var animation_tree: AnimationTree

var blocking: bool = false
var stagger_timer: float = 0.0
var parry_timer: float = 0.0
var parry_cooldown_timer: float = 0.0
var was_blocking: bool = false


func _ready() -> void:
	player = get_node_or_null(player_path) as Node3D
	health = get_node_or_null(health_path)
	stamina = get_node_or_null(stamina_path)
	shield = get_node_or_null(shield_path)
	animation_tree = get_node_or_null(animation_tree_path)

	if player != null:
		model = player.get_node_or_null("Model")


func _process(delta: float) -> void:
	if stagger_timer > 0.0:
		stagger_timer = maxf(0.0, stagger_timer - delta)

		# Guard break: block stays released for the whole stagger,
		# even while the block key is still held. Input is ignored
		# here, so blocking cannot re-engage until the stagger ends.
		return

	if parry_timer > 0.0:
		parry_timer = maxf(0.0, parry_timer - delta)

	if parry_cooldown_timer > 0.0:
		parry_cooldown_timer = maxf(0.0, parry_cooldown_timer - delta)

	var is_shift: bool = Input.is_key_pressed(KEY_SHIFT)
	var is_rmb: bool = Input.is_action_pressed(block_action)

	var has_stamina: bool = (
		stamina == null or float(stamina.get("stamina")) > 0.0
	)

	# Parry: release RMB while blocking was active (timed deflect).
	if was_blocking and not is_rmb and parry_cooldown_timer <= 0.0:
		parry_timer = parry_window_duration
		parry_cooldown_timer = parry_window_duration + parry_cooldown
		_play_oneshot(&"ShieldParryShot")
		print("PARRY WINDOW OPENED")

	# Blocking is ONLY active when RMB is held and Shift is NOT held
	if is_rmb and not is_shift and has_stamina and parry_timer <= 0.0:
		set_blocking(true)
	elif blocking:
		set_blocking(false)

	was_blocking = blocking


# ==================================================
# PUBLIC
# ==================================================

func is_blocking() -> bool:
	return blocking


func is_staggered() -> bool:
	return stagger_timer > 0.0


func get_block_speed_multiplier() -> float:
	return block_move_speed_multiplier if blocking else 1.0


func receive_hit(amount: float, source: Node = null) -> void:
	if parry_timer > 0.0:
		if source != null and is_instance_valid(source) and _is_source_in_front(source):
			parry_timer = 0.0
			var attacker := _get_attacker_from_source(source)
			if attacker != null and attacker.has_method("parry_stun"):
				attacker.parry_stun(1.0)

			blocked.emit(0.0)
			print("PARRY SUCCESSFUL!")
			return

	if not blocking:
		_take_full_damage(amount)
		return

	if source == null or not is_instance_valid(source):
		# Unknown origin: cannot confirm the hit is in front of the shield.
		_take_full_damage(amount)
		return

	if not _is_source_in_front(source):
		_take_full_damage(amount)
		return

	var cost: float = amount * stamina_cost_per_damage

	# spend() clamps stamina at 0 (never negative) and returns false
	# when the pool ends up empty -> guard break.
	if stamina == null or not bool(stamina.call("spend", cost)):
		_guard_break(amount)
		return

	blocked.emit(amount)


func _get_attacker_from_source(source: Node3D) -> Node:
	if source == null:
		return null
	var current: Node = source
	while current != null and current != get_tree().root:
		if current.has_method("parry_stun") or current is CharacterBody3D:
			return current
		current = current.get_parent()
	return null


# ==================================================
# INTERNAL
# ==================================================

func set_blocking(value: bool) -> void:
	if blocking == value:
		return

	blocking = value

	if shield != null and shield.has_method("set_blocking"):
		shield.call("set_blocking", value)

	if animation_tree:
		animation_tree.set("parameters/Sword_Idle/blend_amount", 1.0 if value else 0.0)

	if value:
		block_state_changed.emit(value)


func _play_oneshot(node_name: StringName) -> void:
	if animation_tree == null:
		return

	animation_tree.set("parameters/%s/request" % node_name, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


func _is_source_in_front(source: Node3D) -> bool:
	if model == null or not is_instance_valid(model):
		return false

	var to_source := source.global_position - player.global_position
	to_source.y = 0.0

	if to_source.length_squared() < 0.0001:
		return true

	# Model faces -Z, so its forward vector is -global_basis.z.
	var forward := -model.global_basis.z
	forward.y = 0.0

	if forward.length_squared() < 0.0001:
		return false

	var threshold := cos(deg_to_rad(block_arc_deg * 0.5))

	return forward.normalized().dot(to_source.normalized()) >= threshold


func _take_full_damage(amount: float) -> void:
	if health != null and health.has_method("take_damage"):
		health.call("take_damage", amount)


func _guard_break(amount: float) -> void:
	# Stamina is already clamped at 0 by spend(); pin it defensively.
	if stamina != null:
		stamina.set("stamina", 0.0)

	set_blocking(false)
	stagger_timer = guard_break_stagger_time

	guard_broken.emit()
	_take_full_damage(amount)
