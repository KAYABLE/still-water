
extends CharacterBody3D 

# ==================================================
# CAPSULE PROTOTYPE
# TEMPORARY VISUALS - NO ANIMATION TREE
#
# When replacing with a character:
# 1. Keep the movement / combat logic.
# 2. Replace the visual feedback functions.
# 3. Connect those functions to AnimationTree later.
# ==================================================

@onready var model: Node3D = $Model
@onready var camera_pivot: Node3D = $CameraPivot
@onready var player_stamina: Node = $PlayerStamina
@onready var player_defense: Node = $PlayerDefense
@onready var player_health: Node = $PlayerHealth
@onready var animation_tree: AnimationTree = $Model/UAL1_Standard/AnimationTree

# ==================================================
# MOVEMENT SETTINGS
# ==================================================

@export var speed: float = 5.0
@export var sprint_speed: float = 8.0
@export var acceleration: float = 18.0
@export var turn_speed: float = 10.0
@export var sprint_stamina_drain: float = 10.0


var gravity: float = float(
	ProjectSettings.get_setting("physics/3d/default_gravity")
)

var target_angle: float = 0.0
var lock_target: Node3D = null

# ==================================================
# DODGE SETTINGS
# ==================================================

@export var double_tap_time: float = 0.3

@export var backstep_distance: float = 2.0
@export var backstep_duration: float = 0.35

@export var roll_distance: float = 3.5
@export var roll_duration: float = 0.45

var last_space_press: float = -1.0

var action_timer: float = 0.0
var action_duration: float = 0.0
var action_direction: Vector3 = Vector3.ZERO

var current_action: String = "IDLE"

# ==================================================
# TEMPORARY CAPSULE VISUALS
# ==================================================

var normal_scale: Vector3 = Vector3.ONE
var action_tween: Tween

# ==================================================
# READY
# ==================================================

func _ready() -> void:
	normal_scale = model.scale
	add_to_group("player")
	print("CAPSULE PLAYER READY")


# ==================================================
# LOCK-ON FACING
# ==================================================

func set_lock_target(target: Node3D) -> void:
	lock_target = target


func clear_lock_target() -> void:
	lock_target = null


# ==================================================
# DAMAGE RECEIPT
# ==================================================

func receive_hit(amount: float, source: Node = null) -> void:
	if player_defense != null:
		player_defense.receive_hit(amount, source)
	elif player_health != null and player_health.has_method("take_damage"):
		player_health.take_damage(amount)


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
# TEMPORARY DEBUG FEEDBACK
# REPLACE THESE WITH ANIMATIONS LATER
# ==================================================

func set_action(action_name: String) -> void:
	if current_action == action_name:
		return

	current_action = action_name
	print("PLAYER ACTION: ", current_action)

func capsule_feedback(action_name: String) -> void:
	# Cancel the previous visual effect.
	if action_tween and action_tween.is_running():
		action_tween.kill()

	model.scale = normal_scale

	# TEMPORARY CAPSULE MORPHING.
	# These are visual approximations, NOT real animations.
	match action_name:
		"BACKSTEP":
			model.scale = normal_scale * Vector3(0.85, 0.85, 0.85)
			action_tween = create_tween()
			action_tween.tween_property(
				model, "scale", normal_scale, 0.2
			)

		"ROLL":
			model.scale = normal_scale * Vector3(1.0, 0.65, 1.0)
			action_tween = create_tween()
			action_tween.tween_property(
				model, "scale", normal_scale, 0.3
			)

# ==================================================
# START BACKSTEP
# ==================================================

func start_backstep() -> void:
	if action_timer > 0.0:
		return

	print("BACKSTEP")

	if animation_tree:
		animation_tree.set("parameters/BackstepShot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)

	# Move away from the camera.
	action_direction = camera_pivot.global_basis.z
	action_direction.y = 0.0
	action_direction = action_direction.normalized()

	action_duration = backstep_duration
	action_timer = action_duration

	set_action("BACKSTEP")
	capsule_feedback("BACKSTEP")

# ==================================================
# START ROLL
# ==================================================

func start_roll(direction: Vector3) -> void:
	if action_timer > 0.0:
		return

	if direction.length_squared() < 0.001:
		return

	print("DIRECTIONAL ROLL")

	if animation_tree:
		animation_tree.set("parameters/RollShot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)

	action_direction = direction.normalized()

	action_duration = roll_duration
	action_timer = action_duration

	set_action("ROLL")
	capsule_feedback("ROLL")

# ==================================================
# PHYSICS
# ==================================================

func _physics_process(delta: float) -> void:

	var weight: float = 0.0

	# ----------------------------------------------
	# GRAVITY
	# ----------------------------------------------

	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = 0.0

	# ----------------------------------------------
	# MOVEMENT INPUT
	# ----------------------------------------------

	var input_dir := Input.get_vector(
		"move_left",
		"move_right",
		"move_forward",
        "move_backward"
	)

	var is_locked := _has_valid_lock_target()
	var direction := Vector3.ZERO

	if is_locked:
		# 8-axis movement relative to lock-on target (Souls-like tank controls)
		var to_target := lock_target.global_position - global_position
		to_target.y = 0.0
		var lock_angle: float = 0.0
		if to_target.length_squared() > 0.0001:
			lock_angle = atan2(-to_target.x, -to_target.z)

		var forward_vec := Vector3(
			-sin(lock_angle),
			0.0,
			-cos(lock_angle)
		).normalized()
		var right_vec := Vector3(
			-cos(lock_angle),
			0.0,
			sin(lock_angle)
		).normalized()
		direction = (
			right_vec * input_dir.x
			- forward_vec * input_dir.y
		).normalized()
	else:
		var cam_basis := camera_pivot.global_basis

		var cam_forward := -cam_basis.z
		var cam_right := cam_basis.x

		cam_forward.y = 0.0
		cam_right.y = 0.0

		cam_forward = cam_forward.normalized()
		cam_right = cam_right.normalized()

		direction = (
			cam_right * input_dir.x
			- cam_forward * input_dir.y
		).normalized()

	# ----------------------------------------------
	# SPACE: BACKSTEP / ROLL
	# ----------------------------------------------

	if Input.is_action_just_pressed("sprint_dodge"):
		if action_timer <= 0.0:

			if input_dir.length() < 0.01:
				start_backstep()

			else:
				var now := Time.get_ticks_msec() / 1000.0

				if (
					last_space_press >= 0.0
					and now - last_space_press <= double_tap_time
				):
					start_roll(direction)
					last_space_press = -1.0
				else:
					last_space_press = now

	# ----------------------------------------------
	# ACTION MOVEMENT
	# ----------------------------------------------

	if action_timer > 0.0:
		action_timer = maxf(0.0, action_timer - delta)

		var action_speed := (
			(roll_distance if current_action == "ROLL"
			else backstep_distance)
			/ action_duration
		)

		velocity.x = action_direction.x * action_speed
		velocity.z = action_direction.z * action_speed

		# Face the dodge direction.
		target_angle = atan2(
			-action_direction.x,
			-action_direction.z
		)

		weight = 1.0 - exp(-turn_speed * delta)

		model.rotation.y = lerp_angle(
			model.rotation.y,
			target_angle,
			weight
		)

		move_and_slide()

		if action_timer <= 0.0:
			set_action("IDLE")

		return

	# ----------------------------------------------
	# CHARACTER FACING
	# ----------------------------------------------

	if _has_valid_lock_target():
		var to_target := lock_target.global_position - global_position
		to_target.y = 0.0

		if to_target.length_squared() > 0.0001:
			target_angle = atan2(
				-to_target.x,
				-to_target.z
			)
	elif direction.length() > 0.01:
		target_angle = atan2(
			-direction.x,
			-direction.z
		)

	weight = 1.0 - exp(-turn_speed * delta)

	model.rotation.y = lerp_angle(
		model.rotation.y,
		target_angle,
		weight
	)

	# ----------------------------------------------
	# SPRINT
	# ----------------------------------------------

	var is_blocking: bool = (
		player_defense != null
		and bool(player_defense.is_blocking())
	)

	var has_stamina: bool = (
		player_stamina == null
		or player_stamina.stamina > 0.0
	)

	var is_sprinting: bool = (
		Input.is_action_pressed("sprint_dodge")
		and input_dir.length() > 0.01
		and has_stamina
		and not is_blocking
	)

	if is_sprinting and player_stamina != null:
		if not player_stamina.spend(sprint_stamina_drain * delta):
			is_sprinting = false

	var current_speed := (
		sprint_speed if is_sprinting else speed
	)

	if is_blocking:
		current_speed *= player_defense.get_block_speed_multiplier()

	# ----------------------------------------------
	# HORIZONTAL MOVEMENT
	# ----------------------------------------------

	var target_velocity := direction * current_speed

	var horizontal_velocity := Vector3(
		velocity.x, 0.0, velocity.z
	)

	horizontal_velocity = horizontal_velocity.move_toward(
		target_velocity,
		acceleration * delta
	)

	velocity.x = horizontal_velocity.x
	velocity.z = horizontal_velocity.z

	# ----------------------------------------------
	# TEMPORARY ACTION DEBUG
	# ----------------------------------------------

	if input_dir.length() > 0.01:
		if is_sprinting:
			set_action("SPRINT")
		else:
			set_action("WALK")
	else:
		set_action("IDLE")

	if animation_tree:
		var target_blend := 0.0
		if action_timer <= 0.0 and input_dir.length() > 0.01:
			target_blend = 8.0 if is_sprinting else 5.0
		animation_tree.set("parameters/Locomotion/blend_position", target_blend)

	move_and_slide()
