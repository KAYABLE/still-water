extends CharacterBody3D

# ==================================================
# PLAYER CONTROLLER
# Movement, dodges (roll / backstep), locomotion blending.
# Dodge timing follows the animation: an action ends when its
# pose ends, not on a guessed timer.
# ==================================================

@onready var model: Node3D = $Model
@onready var camera_pivot: Node3D = $CameraPivot
@onready var player_stamina: Node = $PlayerStamina
@onready var player_defense: Node = $PlayerDefense
@onready var player_health: Node = $PlayerHealth
@onready var animation_tree: AnimationTree = $Model/UAL1_Standard/AnimationTree

# ---------- Movement ----------
@export var speed: float = 5.0          # default jog
@export var walk_speed: float = 2.5     # used when locked on
@export var sprint_speed: float = 8.0
@export var acceleration: float = 18.0
@export var turn_speed: float = 10.0
@export var sprint_stamina_drain: float = 10.0

# ---------- Dodge ----------
@export var double_tap_time: float = 0.3
@export var backstep_distance: float = 2.0
@export var roll_distance: float = 3.5

## Clip ids used to read the real animation length at runtime.
@export var roll_clip_id: String = "a00_0700"
@export var backstep_clip_id: String = "a00_0680"

## Used only if the clip can't be found in the AnimationPlayer.
@export var roll_fallback_duration: float = 0.45
@export var backstep_fallback_duration: float = 0.35

## Stick input inside the last this fraction of a roll hands over to walking.
@export_range(0.0, 0.5) var roll_cancel_ratio: float = 0.25

## Longest the capsule waits for a pose that runs past its timer.
const ACTION_POSE_WAIT_LIMIT: float = 0.5

const ACTION_NONE: StringName = &""
const ACTION_ROLL: StringName = &"ROLL"
const ACTION_BACKSTEP: StringName = &"BACKSTEP"

var gravity: float = float(
	ProjectSettings.get_setting("physics/3d/default_gravity")
)

var target_angle: float = 0.0
var lock_target: Node3D = null

var last_space_press: float = -1.0

var current_action: StringName = ACTION_NONE
var action_timer: float = 0.0
var action_duration: float = 0.0
var action_direction: Vector3 = Vector3.ZERO
var action_speed: float = 0.0
var overrun_timer: float = 0.0


# ==================================================
# READY / LOCK-ON
# ==================================================

func _ready() -> void:
	add_to_group("player")


func set_lock_target(target: Node3D) -> void:
	lock_target = target


func clear_lock_target() -> void:
	lock_target = null


func _has_valid_lock_target() -> bool:
	if lock_target == null or not is_instance_valid(lock_target):
		return false

	if lock_target.is_queued_for_deletion():
		return false

	if lock_target.has_method("is_alive") and not lock_target.is_alive():
		return false

	var hp = lock_target.get("health")
	if typeof(hp) == TYPE_FLOAT or typeof(hp) == TYPE_INT:
		if float(hp) <= 0.0:
			return false

	return true


# ==================================================
# DAMAGE RECEIPT
# ==================================================

func receive_hit(amount: float, source: Node = null) -> void:
	if player_defense != null:
		player_defense.receive_hit(amount, source)
	elif player_health != null and player_health.has_method("take_damage"):
		player_health.take_damage(amount)


# ==================================================
# ANIMATION HELPERS
# ==================================================

func _get_animation_player() -> AnimationPlayer:
	if animation_tree == null:
		return null

	var path: NodePath = animation_tree.anim_player
	if path.is_empty():
		return null

	return animation_tree.get_node_or_null(path) as AnimationPlayer


## Length of the clip whose id (e.g. "a00_0700") matches, or fallback.
func _clip_length(clip_id: String, fallback: float) -> float:
	var ap := _get_animation_player()
	if ap == null:
		return fallback

	for full_name in ap.get_animation_list():
		var parts := String(full_name).get_file().split("|")
		if parts[parts.size() - 1] == clip_id:
			return ap.get_animation(full_name).length

	push_warning("Player: clip '%s' not found, using fallback %.2fs" % [clip_id, fallback])
	return fallback


func _oneshot_name(action: StringName) -> StringName:
	return &"RollShot" if action == ACTION_ROLL else &"BackstepShot"


## Public entry point: fires a OneShot animation node (attacks, parry).
func play_oneshot(node_name: StringName) -> void:
	_fire_oneshot(node_name)


func _fire_oneshot(node_name: StringName) -> void:
	if animation_tree != null:
		animation_tree.set(
			"parameters/%s/request" % node_name,
			AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE
		)


func _fade_out_oneshot(node_name: StringName) -> void:
	if animation_tree != null:
		animation_tree.set(
			"parameters/%s/request" % node_name,
			AnimationNodeOneShot.ONE_SHOT_REQUEST_FADE_OUT
		)


func _oneshot_active(node_name: StringName) -> bool:
	return animation_tree != null and bool(
		animation_tree.get("parameters/%s/active" % node_name)
	)


# ==================================================
# DODGES
# ==================================================

func _start_dodge(action: StringName, direction: Vector3, distance: float, duration: float) -> void:
	current_action = action
	action_direction = direction
	action_duration = maxf(duration, 0.05)
	action_timer = action_duration
	action_speed = distance / action_duration
	overrun_timer = 0.0

	_fire_oneshot(_oneshot_name(action))


func _start_backstep() -> void:
	# Travel is away from the camera. The model will face the enemy.
	var back := camera_pivot.global_basis.z
	back.y = 0.0
	if back.length_squared() < 0.0001:
		return

	var duration := _clip_length(backstep_clip_id, backstep_fallback_duration)
	_start_dodge(ACTION_BACKSTEP, back.normalized(), backstep_distance, duration)


func _start_roll(direction: Vector3) -> void:
	direction.y = 0.0
	if direction.length_squared() < 0.001:
		return

	var duration := _clip_length(roll_clip_id, roll_fallback_duration)
	_start_dodge(ACTION_ROLL, direction.normalized(), roll_distance, duration)


func _handle_dodge_input(input_dir: Vector2, direction: Vector3) -> void:
	if not Input.is_action_just_pressed("sprint_dodge"):
		return
	if current_action != ACTION_NONE:
		return

	if input_dir.length() < 0.01:
		_start_backstep()
		return

	var now := Time.get_ticks_msec() / 1000.0
	if last_space_press >= 0.0 and now - last_space_press <= double_tap_time:
		_start_roll(direction)
		last_space_press = -1.0
	else:
		last_space_press = now


## Advances the current dodge. Returns true while the dodge still
## controls the capsule, false once it has ended (or was cancelled).
func _update_action(delta: float, input_dir: Vector2) -> bool:
	if current_action == ACTION_NONE:
		return false

	if action_timer > 0.0:
		action_timer = maxf(0.0, action_timer - delta)

		# Roll cancel: stick input in the final part hands over to walking.
		if (
			current_action == ACTION_ROLL
			and input_dir.length() > 0.01
			and action_timer <= action_duration * roll_cancel_ratio
		):
			_fade_out_oneshot(&"RollShot")
			_end_action()
			return false

		velocity.x = action_direction.x * action_speed
		velocity.z = action_direction.z * action_speed
		return true

	# Timer finished. Return to idle immediately instead of waiting
	# for the pose to run out.
	_end_action()
	return false


func _end_action() -> void:
	current_action = ACTION_NONE
	action_timer = 0.0
	overrun_timer = 0.0
	# Keep the facing the model ended on, so it never snaps back.
	target_angle = model.rotation.y


# ==================================================
# PHYSICS
# ==================================================

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = 0.0

	var input_dir := Input.get_vector(
		"move_left", "move_right", "move_forward", "move_backward"
	)
	var direction := _get_move_direction(input_dir)
	var is_blocking := _is_blocking()

	_handle_dodge_input(input_dir, direction)

	var acting := _update_action(delta, input_dir)
	_update_facing(direction, is_blocking, delta)

	# Lock WASD movement during any animation that should not be interrupted:
	# hit stagger, parry, attack (light/heavy oneshots), item swap, or active dodge (roll/backstep).
	var movement_locked := false
	if player_defense != null:
		movement_locked = bool(player_defense.is_staggered()) or bool(player_defense.is_parrying())
	if animation_tree != null and not movement_locked:
		movement_locked = bool(animation_tree.get("parameters/Sword_Attack/active")) or \
			bool(animation_tree.get("parameters/HeavySwordAttack/active")) or \
			bool(animation_tree.get("parameters/SwapShot/active"))

	if movement_locked or acting:
		if acting:
			# Dodge still controls its own movement.
			move_and_slide()
		else:
			velocity.x = 0.0
			velocity.z = 0.0
			move_and_slide()
		return

	_update_movement(input_dir, direction, is_blocking, delta)
	move_and_slide()


func _get_move_direction(input_dir: Vector2) -> Vector3:
	if _has_valid_lock_target():
		# Movement relative to the lock-on target (strafe / tank controls).
		var to_target := lock_target.global_position - global_position
		to_target.y = 0.0

		var lock_angle: float = 0.0
		if to_target.length_squared() > 0.0001:
			lock_angle = atan2(-to_target.x, -to_target.z)

		var forward_vec := Vector3(-sin(lock_angle), 0.0, -cos(lock_angle)).normalized()
		var right_vec := Vector3(cos(lock_angle), 0.0, -sin(lock_angle)).normalized()

		return (right_vec * input_dir.x - forward_vec * input_dir.y).normalized()

	# Camera-relative movement.
	var cam_basis := camera_pivot.global_basis
	var cam_forward := -cam_basis.z
	var cam_right := cam_basis.x
	cam_forward.y = 0.0
	cam_right.y = 0.0
	cam_forward = cam_forward.normalized()
	cam_right = cam_right.normalized()

	return (cam_right * input_dir.x - cam_forward * input_dir.y).normalized()


func _is_blocking() -> bool:
	return player_defense != null and bool(player_defense.is_blocking())


## Facing rules, highest priority first:
## dodge actions > shielding (walk toward pressed direction, all 8 ways) >
## locked + idle (face target) > free movement (turn and run any direction).
##
## When holding the shield (RMB), the model turns toward the pressed
## direction so you can walk back / side / forward in all 8 directions
## at walk speed. When not shielding, the player moves like usual
## (jog default, sprint as a modifier). While locked on and standing
## still, the model keeps facing the target.
func _update_facing(direction: Vector3, is_blocking: bool, delta: float) -> void:
	if current_action == ACTION_BACKSTEP:
		# Face opposite to travel, which is toward the enemy.
		target_angle = atan2(action_direction.x, action_direction.z)
	elif current_action == ACTION_ROLL:
		target_angle = atan2(-action_direction.x, -action_direction.z)
	elif is_blocking:
		if _has_valid_lock_target():
			# Locked + blocking: keep facing the target so the upper
			# body stays aimed at the enemy while the legs strafe
			# all 8 directions through ShieldLocomotion.
			var to_target := lock_target.global_position - global_position
			to_target.y = 0.0
			if to_target.length_squared() > 0.0001:
				target_angle = atan2(-to_target.x, -to_target.z)
		elif direction.length() > 0.01:
			# Free blocking: turn toward the pressed direction so
			# back / side / forward all actually move that way.
			target_angle = atan2(-direction.x, -direction.z)
	elif _has_valid_lock_target() and direction.length() <= 0.01:
		# Locked, not blocking, idle: face the target.
		var to_target := lock_target.global_position - global_position
		to_target.y = 0.0
		if to_target.length_squared() > 0.0001:
			target_angle = atan2(-to_target.x, -to_target.z)
	elif direction.length() > 0.01:
		# Free movement: turn and run toward the pressed direction.
		target_angle = atan2(-direction.x, -direction.z)

	var weight := 1.0 - exp(-turn_speed * delta)
	model.rotation.y = lerp_angle(model.rotation.y, target_angle, weight)


func _update_movement(input_dir: Vector2, direction: Vector3, is_blocking: bool, delta: float) -> void:
	var has_stamina: bool = player_stamina == null or player_stamina.stamina > 0.0

	var is_sprinting: bool = (
		Input.is_action_pressed("sprint_dodge")
		and input_dir.length() > 0.01
		and has_stamina
		and not is_blocking
	)

	if is_sprinting and player_stamina != null:
		if not player_stamina.spend(sprint_stamina_drain * delta):
			is_sprinting = false

	# Hold the shield (RMB) to walk; otherwise jog by default,
	# sprint as a modifier.
	var current_speed: float
	if is_blocking:
		current_speed = walk_speed
	elif is_sprinting:
		current_speed = sprint_speed
	else:
		current_speed = speed

	if is_blocking:
		current_speed *= player_defense.get_block_speed_multiplier()

	var target_velocity := direction * current_speed
	var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(
		target_velocity, acceleration * delta
	)
	velocity.x = horizontal.x
	velocity.z = horizontal.z

	_update_locomotion(input_dir, direction, is_sprinting, is_blocking)


func _update_locomotion(input_dir: Vector2, direction: Vector3, is_sprinting: bool, is_blocking: bool) -> void:
	if animation_tree == null:
		return

	var target_blend := 0.0
	if input_dir.length() > 0.01:
		target_blend = 8.0 if is_sprinting else 5.0
	animation_tree.set("parameters/Locomotion/blend_position", target_blend)

	# While blocking, feed the movement direction in model-local space
	# to the shield blend space: +x = right, +y = forward.
	if is_blocking:
		var right_axis := model.global_basis.x
		var fwd_axis := -model.global_basis.z

		if right_axis.length_squared() > 0.0001 and fwd_axis.length_squared() > 0.0001:
			animation_tree.set(
				"parameters/ShieldLocomotion/blend_position",
				Vector2(
					right_axis.normalized().dot(direction),
					fwd_axis.normalized().dot(direction)
				)
			)
