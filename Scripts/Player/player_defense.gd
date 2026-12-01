extends Node

# ==================================================
# PLAYER DEFENSE (SHIELD BLOCK / PARRY)
#
# Receives hits routed from the player's Hurtbox
# (see Hurtbox.apply_hit -> receive_hit). Decides
# full damage vs. blocked vs. guard break.
#
# Animation is owned by PlayerAnimator: this script only
# tells it "blocking on/off", which shield is equipped
# and "parry now". The animator picks the matching pose
# (normal shield, greatshield, or the a15 Two-Handed
# Shield set when the shield is held in the right hand /
# two-handed) from the weapon style.
# ==================================================

signal block_state_changed(is_blocking: bool)
signal blocked(amount: float)
signal guard_broken

@export var player_path: NodePath = ^".."
@export var health_path: NodePath = ^"../PlayerHealth"
@export var stamina_path: NodePath = ^"../PlayerStamina"
@export var shield_path: NodePath = ^"../Model/UAL1_Standard/Armature/GeneralSkeleton/LeftHandAttachment/TestSheild"
@export var equipment_visual_path: NodePath = ^"../EquipmentVisualController"
@export var equipment_controller_path: NodePath = ^"../EquipmentController"
@export var animator_path: NodePath = ^"../Animator"

@export var block_action: StringName = &"leftAttack"
@export var block_arc_deg: float = 120.0
@export var stamina_cost_per_damage: float = 0.8
## Movement speed while blocking. 0 = the character stays put
## and only the legs animate through the 8-way blend space.
@export var block_move_speed_multiplier: float = 0.5
@export var guard_break_stagger_time: float = 0.5

@export_group("Parry")
## Fraction of the parry clip during which an incoming hit is parried.
@export_range(0.05, 1.0) var parry_window_ratio: float = 0.45
@export var parry_min_window: float = 0.12
@export var parry_cooldown: float = 0.4

var player: Node3D
var model: Node3D
var health: Node
var stamina: Node
var shield: Node
var animator: PlayerAnimator
var equipment_controller: Node
var equipment_visual: Node

var blocking: bool = false
var parrying: bool = false
var stagger_timer: float = 0.0
var parry_timer: float = 0.0
var parry_cooldown_timer: float = 0.0


func _ready() -> void:
	player = get_node_or_null(player_path) as Node3D
	health = get_node_or_null(health_path)
	stamina = get_node_or_null(stamina_path)
	shield = get_node_or_null(shield_path)
	animator = get_node_or_null(animator_path) as PlayerAnimator
	equipment_controller = get_node_or_null(equipment_controller_path)
	equipment_visual = get_node_or_null(equipment_visual_path)

	if player != null:
		model = player.get_node_or_null("Model")

	_push_shield_state()


func _process(delta: float) -> void:
	_push_shield_state()

	if stagger_timer > 0.0:
		stagger_timer = maxf(0.0, stagger_timer - delta)

		# Guard break: block stays released for the whole stagger,
		# even while the block key is still held. Input is ignored
		# here, so blocking cannot re-engage until the stagger ends.
		return

	if parry_timer > 0.0:
		parry_timer = maxf(0.0, parry_timer - delta)
		if parry_timer <= 0.0:
			parrying = false
			# Release the shield after a parry so it doesn't stay active.
			set_blocking(false)

	if parry_cooldown_timer > 0.0:
		parry_cooldown_timer = maxf(0.0, parry_cooldown_timer - delta)

	var is_shift: bool = Input.is_key_pressed(KEY_SHIFT)
	var is_rmb: bool = Input.is_action_pressed(block_action)
	var rmb_just_pressed: bool = Input.is_action_just_pressed(block_action)

	var has_stamina: bool = (
		stamina == null or float(stamina.get("stamina")) > 0.0
	)

	# Two-handing a weapon puts the shield away: no block and no parry
	# until it is lowered again. Two-handing a shield still blocks.
	if animator != null and animator.is_two_handed() and not _right_hand_is_shield():
		set_blocking(false)
		return

	# Parry: Shift + RMB press fires the parry oneshot animation.
	if rmb_just_pressed and is_shift and parry_cooldown_timer <= 0.0 and not parrying:
		if animator != null and animator.can_parry():
			parrying = true
			parry_cooldown_timer = parry_window_ratio + parry_cooldown

			var clip_length: float = animator.play_parry()
			parry_timer = maxf(parry_min_window, clip_length * parry_window_ratio)

			print("PARRY")
			return

	# Blocking is ONLY active when RMB is held and Shift is NOT held.
	# While parrying, do not re-engage block so the parry animation isn't cut.
	# Parry cooldown gates parrying, not blocking — you can raise your shield
	# right after a parry.
	if is_rmb and not is_shift and has_stamina and parry_timer <= 0.0 and not parrying:
		set_blocking(true)
	elif blocking and not parrying:
		set_blocking(false)


# ==================================================
# PUBLIC
# ==================================================

func is_blocking() -> bool:
	return blocking


func is_parrying() -> bool:
	return parrying


func is_staggered() -> bool:
	return stagger_timer > 0.0


func get_block_speed_multiplier() -> float:
	return block_move_speed_multiplier if blocking else 1.0


func receive_hit(amount: float, source: Node = null) -> void:
	if parry_timer > 0.0:
		if source != null and is_instance_valid(source) and _is_source_in_front(source):
			# End the whole parry, not just the window: _process only clears
			# `parrying` while parry_timer > 0, so zeroing the timer here would
			# leave parrying stuck true and lock WASD forever (player.gd reads
			# is_parrying() to gate movement).
			parry_timer = 0.0
			parrying = false
			var attacker := _get_attacker_from_source(source)
			if attacker != null and attacker.has_method("parry_stun"):
				attacker.parry_stun(1.0)

			blocked.emit(0.0)
			print("PARRY SUCCESSFUL!")
			return

	if not blocking:
		_take_full_damage(amount, source)
		return

	if source == null or not is_instance_valid(source):
		# Unknown origin: cannot confirm the hit is in front of the shield.
		_take_full_damage(amount, source)
		return

	if not _is_source_in_front(source):
		_take_full_damage(amount, source)
		return

	var cost: float = amount * stamina_cost_per_damage

	# spend() clamps stamina at 0 (never negative) and returns false
	# when the pool ends up empty -> guard break.
	if stamina == null or not bool(stamina.call("spend", cost)):
		_guard_break(amount)
		return

	# Shield pushed back: play the block-hit reaction when stamina is reduced.
	_play_hit_reaction(source, true)

	blocked.emit(amount)


func _right_hand_is_shield() -> bool:
	if equipment_controller == null or not equipment_controller.has_method("get_active_right"):
		return false
	return equipment_controller.get_active_right() is ShieldData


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
# SHIELD STATE -> ANIMATOR
# ==================================================

## Tells the animator which block set to use: a greatshield pose, the
## normal shield pose, or the a15 Two-Handed Shield set when the shield
## is in the right hand / two-handed.
func _push_shield_state() -> void:
	if animator == null or equipment_controller == null:
		return
	if not equipment_controller.has_method("get_active_left"):
		return

	var shield_item: Resource = equipment_controller.get_active_left()
	var right_handed := false

	# A shield equipped in the right hand is a right-handed block.
	if equipment_controller.has_method("get_active_right"):
		var right_item: Resource = equipment_controller.get_active_right()
		if right_item is ShieldData:
			shield_item = right_item
			right_handed = true

	if not (shield_item is ShieldData):
		# No shield equipped: the shield-specific block and parry sets
		# are unavailable.
		animator.set_shield_state(false, false, false)
		return

	var shield_data := shield_item as ShieldData
	animator.set_shield_state(
		shield_data.wepmotion_category == 47,
		shield_data.can_parry,
		right_handed
	)


# ==================================================
# INTERNAL
# ==================================================

## Plays a hit-reaction one-shot based on damage type and direction.
## - blocking=true  : shield push-back (a00_0146)
## - blocking=false : full-damage reaction (a00_2003 family, directional)
func _play_hit_reaction(source: Node = null, blocking: bool = false) -> void:
	if animator == null:
		return

	if blocking:
		# Shield pushed back by the hit.
		animator.play_oneshot(&"HitReactBlock")
		return

	# Full-damage hit: pick direction based on where the hit came from.
	var hit_clip: StringName = &"HitReactFront"

	if source != null and is_instance_valid(source) and model != null:
		var source_3d := source as Node3D
		if source_3d != null:
			var to_source: Vector3 = source_3d.global_position - player.global_position
			to_source.y = 0.0

			if to_source.length_squared() > 0.0001:
				var forward := -model.global_basis.z
				forward.y = 0.0
				if forward.length_squared() > 0.0001:
					forward = forward.normalized()
					var to_src = to_source.normalized()
					var dot := forward.dot(to_src)
					var side := forward.cross(to_src).y

					if dot > 0.7:
						hit_clip = &"HitReactFront"
					elif dot < -0.7:
						hit_clip = &"HitReactBack"
					elif side > 0.0:
						hit_clip = &"HitReactLeft"
					else:
						hit_clip = &"HitReactRight"

	animator.play_oneshot(hit_clip)


func set_blocking(value: bool) -> void:
	if blocking == value:
		return

	blocking = value

	var active_shield := _resolve_shield()
	if active_shield != null and active_shield.has_method("set_blocking"):
		active_shield.call("set_blocking", value)

	if animator != null:
		animator.set_blocking(value)

	if value:
		block_state_changed.emit(value)


# The shield is whatever EquipmentVisualController currently holds in
# the left hand; fall back to a statically placed shield if present.
func _resolve_shield() -> Node:
	if equipment_visual != null and equipment_visual.has_method("get_current_left_mesh"):
		var mesh: Node = equipment_visual.get_current_left_mesh()
		if mesh != null:
			return mesh
	return shield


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


func _take_full_damage(
	amount: float,
	source: Node = null,
	play_reaction: bool = true
) -> void:
	# Play the full-damage hit reaction (a00_2003 family) based on hit
	# direction. Guard break skips it because it already fired its own,
	# heavier reaction and must not have it overridden.
	if play_reaction:
		_play_hit_reaction(source, false)

	if health != null and health.has_method("take_damage"):
		health.call("take_damage", amount)


func _guard_break(amount: float) -> void:
	# Stamina is already clamped at 0 by spend(); pin it defensively.
	if stamina != null:
		stamina.set("stamina", 0.0)

	set_blocking(false)
	stagger_timer = guard_break_stagger_time

	guard_broken.emit()

	# Guard-break hit reaction (heavier stumble). Damage is applied
	# without a second reaction so this pose is not overridden.
	if animator != null:
		animator.play_oneshot(&"HitReactGuardBreak")

	_take_full_damage(amount, null, false)
