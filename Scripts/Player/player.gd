extends CharacterBody3D

# ==================================================
# PLAYER CONTROLLER
#
# Dark Souls-style movement:
#
# - camera-relative 8-way jog by default;
# - hold dodge (Space) while moving to sprint, with stamina drain;
# - tap dodge while moving to roll, while standing still to backstep;
# - a short invulnerability window during both dodges;
# - lock-on makes the body face the target and strafes 8 ways at walk
#   speed, so the legs match the movement instead of sliding;
# - full-body actions (attacks, hit reactions) root the capsule;
# - dodge timing is read from the DS1 clips, not guessed.
#
# Animation work lives in PlayerAnimator; this script decides what the
# character does and how the capsule moves.
# ==================================================

const PlayerAnimatorScript = preload("res://Scripts/Player/player_animator.gd")

@onready var model: Node3D = $Model
@onready var camera_pivot: Node3D = $CameraPivot
@onready var hurtbox: Area3D = $Hurtbox
@onready var player_stamina: Node = $PlayerStamina
@onready var player_defense: Node = $PlayerDefense
@onready var player_health: Node = $PlayerHealth
@onready var animator: PlayerAnimatorScript = $Animator

# ---------- Movement ----------
@export_group("Movement")
@export var jog_speed: float = 5.0
@export var sprint_speed: float = 8.0
## Locked-on movement and shield walking use the original DS1 walk pace.
@export var walk_speed: float = 2.5
@export var acceleration: float = 18.0
@export var deceleration: float = 26.0
@export var turn_speed: float = 14.0
@export_range(0.0, 1.0) var air_control: float = 0.35

# ---------- Sprint ----------
@export_group("Sprint")
@export var sprint_stamina_drain: float = 10.0
## Hold the dodge button this long to sprint. Release before it and the
## press becomes a roll/backstep, exactly like DS1's B button.
@export var sprint_hold_delay: float = 0.18
## A press released before this counts as a tap, not a held sprint.
@export var dodge_tap_time: float = 0.24

# ---------- Dodge ----------
@export_group("Dodge")
@export var roll_distance: float = 3.5
@export var backstep_distance: float = 2.0
@export var roll_stamina_cost: float = 25.0
@export var backstep_stamina_cost: float = 15.0

## Invulnerability window as a fraction of the dodge clip. 0 = the
## start of the clip, 1 = the end.
@export_range(0.0, 1.0) var roll_iframe_start: float = 0.05
@export_range(0.0, 1.0) var roll_iframe_end: float = 0.62
@export_range(0.0, 1.0) var backstep_iframe_start: float = 0.02
@export_range(0.0, 1.0) var backstep_iframe_end: float = 0.45

## Stick input inside the last this fraction of a roll hands over to
## walking, letting a roll flow back into movement.
@export_range(0.0, 0.5) var roll_cancel_ratio: float = 0.25

## Clip ids used to read the real animation length at runtime.
@export var roll_clip_id: String = "a00_0700"
@export var backstep_clip_id: String = "a00_0680"

## Used only if the clip can't be found in the AnimationPlayer.
@export var roll_fallback_duration: float = 0.45
@export var backstep_fallback_duration: float = 0.35

const ACTION_NONE: StringName = &""
const ACTION_ROLL: StringName = &"ROLL"
const ACTION_BACKSTEP: StringName = &"BACKSTEP"

var gravity: float = float(
	ProjectSettings.get_setting("physics/3d/default_gravity")
)

var target_angle: float = 0.0
var lock_target: Node3D = null

## Set by scripted movement (walking up to a well). While true WASD and
## dodge input are ignored, but gravity, collisions and facing keep
## running so the capsule never floats or freezes mid-step.
var input_locked: bool = false

# ---------- Dodge state ----------
var current_action: StringName = ACTION_NONE
var action_timer: float = 0.0
var action_duration: float = 0.0
var action_direction: Vector3 = Vector3.ZERO
var action_speed: float = 0.0
var iframe_start: float = 0.0
var iframe_end: float = 0.0

# ---------- Sprint state ----------
var is_sprinting: bool = false
var dodge_hold_time: float = 0.0


# ==================================================
# READY / LOCK-ON
# ==================================================

func _ready() -> void:
	add_to_group("player")


func set_lock_target(target: Node3D) -> void:
	lock_target = target


func clear_lock_target() -> void:
	lock_target = null


func has_lock_target() -> bool:
	return _has_valid_lock_target()


## Read by CombatController to pick running / rolling attacks.
func get_movement_action() -> StringName:
	return current_action


func is_sprinting_now() -> bool:
	return is_sprinting


func is_two_handed() -> bool:
	return animator != null and animator.is_two_handed()


func get_lock_target() -> Node3D:
	return lock_target if _has_valid_lock_target() else null


## Point the model at a world position without needing input to drive it.
## Used while input_locked, e.g. turning to face a well on arrival.
func face_towards(point: Vector3) -> void:
	var to_target := point - global_position
	to_target.y = 0.0
	if to_target.length_squared() > 0.0001:
		target_angle = atan2(-to_target.x, -to_target.z)


## Take or hand back control of the capsule for scripted movement.
## `walk_blend` drives the locomotion blend space directly so a scripted
## walk animates instead of sliding on idle feet; handing control back
## always resets the blend to real speed.
func set_control_locked(locked: bool, walk_blend: float = 0.0) -> void:
	input_locked = locked
	is_sprinting = false
	dodge_hold_time = 0.0
	if animator != null:
		animator.set_scripted_walk(locked, walk_blend)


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


func _lock_angle() -> float:
	var to_target := lock_target.global_position - global_position
	to_target.y = 0.0
	if to_target.length_squared() < 0.0001:
		return target_angle
	return atan2(-to_target.x, -to_target.z)


# ==================================================
# DAMAGE RECEIPT
# ==================================================

func receive_hit(amount: float, source: Node = null) -> void:
	# A hit interrupts a dodge. Otherwise the roll/backstep one-shot keeps
	# steering the capsule while the damage reaction plays on the spot.
	if current_action != ACTION_NONE:
		_fade_out_oneshot(&"RollShot")
		_fade_out_oneshot(&"BackstepShot")
		_end_action()

	if player_defense != null:
		player_defense.receive_hit(amount, source)
	elif player_health != null and player_health.has_method("take_damage"):
		player_health.take_damage(amount)


# ==================================================
# ANIMATION HELPERS
# ==================================================

func _oneshot_name(action: StringName) -> StringName:
	return &"RollShot" if action == ACTION_ROLL else &"BackstepShot"


## Public entry point: fires a OneShot animation node (attacks, parry).
func play_oneshot(node_name: StringName) -> void:
	if animator != null:
		animator.play_oneshot(node_name)


func _fade_out_oneshot(node_name: StringName) -> void:
	if animator != null:
		animator.fade_out_oneshot(node_name)


# ==================================================
# DODGE / SPRINT INPUT
# ==================================================
# DS1's B button (Space here) is both sprint and dodge:
# - press and hold while moving -> sprint after a short delay;
# - quick tap -> roll while moving, backstep while standing;
# - holding without movement does nothing.
#
# The action fires on release for a tap, which is what makes one
# button able to serve both purposes without eating a roll input.

func _process_dodge_input(delta: float, input_dir: Vector2, direction: Vector3) -> void:
	if input_locked:
		is_sprinting = false
		dodge_hold_time = 0.0
		return

	var held := Input.is_action_pressed("sprint_dodge")
	var released := Input.is_action_just_released("sprint_dodge")

	if Input.is_action_just_pressed("sprint_dodge"):
		dodge_hold_time = 0.0

	if held:
		dodge_hold_time += delta

	var blocking := _is_blocking()
	var movement_held := input_dir.length() > 0.01

	# Sprint: unlocked only. The locked-on strafe set is a walk, so
	# sprinting would desync the legs from the capsule.
	is_sprinting = (
		held
		and dodge_hold_time >= sprint_hold_delay
		and movement_held
		and not blocking
		and not _has_valid_lock_target()
		and _can_afford_sprint()
	)

	if is_sprinting and player_stamina != null:
		if not bool(player_stamina.call("spend", sprint_stamina_drain * delta)):
			is_sprinting = false

	if released:
		var was_tap := dodge_hold_time < dodge_tap_time
		dodge_hold_time = 0.0
		is_sprinting = false

		if was_tap and current_action == ACTION_NONE:
			_try_start_dodge(input_dir, direction)


func _try_start_dodge(input_dir: Vector2, direction: Vector3) -> void:
	# A dodge cannot cancel an attack, parry, swap or damage reaction.
	if animator != null and animator.is_action_locked():
		return

	if player_defense != null:
		if bool(player_defense.call("is_staggered")) or bool(player_defense.call("is_parrying")):
			return

	if input_dir.length() > 0.01 and direction.length_squared() > 0.001:
		if not _spend_stamina(roll_stamina_cost):
			return
		_start_roll(direction)
	else:
		if not _spend_stamina(backstep_stamina_cost):
			return
		_start_backstep()


func _can_afford_sprint() -> bool:
	return player_stamina == null or float(player_stamina.get("stamina")) > 0.0


func _spend_stamina(amount: float) -> bool:
	if player_stamina == null:
		return true
	if float(player_stamina.get("stamina")) < amount:
		return false
	return bool(player_stamina.call("spend", amount))


# ==================================================
# DODGES
# ==================================================

func _start_dodge(
	action: StringName,
	direction: Vector3,
	distance: float,
	duration: float,
	start_ratio: float,
	end_ratio: float
) -> void:
	current_action = action
	action_direction = direction
	action_duration = maxf(duration, 0.05)
	action_timer = action_duration
	action_speed = distance / action_duration
	iframe_start = start_ratio
	iframe_end = end_ratio
	_update_iframes()

	play_oneshot(_oneshot_name(action))


func _start_backstep() -> void:
	# Backstep travels opposite the model's facing, not the camera.
	var back := model.global_basis.z
	back.y = 0.0
	if back.length_squared() < 0.0001:
		back = camera_pivot.global_basis.z
		back.y = 0.0
	if back.length_squared() < 0.0001:
		return

	var duration := animator.get_clip_length(backstep_clip_id, backstep_fallback_duration)
	_start_dodge(
		ACTION_BACKSTEP,
		back.normalized(),
		backstep_distance,
		duration,
		backstep_iframe_start,
		backstep_iframe_end
	)


func _start_roll(direction: Vector3) -> void:
	direction.y = 0.0
	if direction.length_squared() < 0.001:
		return

	var duration := animator.get_clip_length(roll_clip_id, roll_fallback_duration)
	_start_dodge(
		ACTION_ROLL,
		direction.normalized(),
		roll_distance,
		duration,
		roll_iframe_start,
		roll_iframe_end
	)


## Advances the current dodge. Returns true while the dodge still
## controls the capsule, false once it has ended (or was cancelled).
func _update_action(delta: float, input_dir: Vector2) -> bool:
	if current_action == ACTION_NONE:
		return false

	if action_timer > 0.0:
		action_timer = maxf(0.0, action_timer - delta)
		_update_iframes()

		# Roll cancel: stick input in the final part hands over to movement.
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

	_end_action()
	return false


## Hurtbox becomes untargetable during the i-frame window, so an
## incoming sword Area3D cannot register a hit through a roll.
func _update_iframes() -> void:
	if hurtbox == null:
		return

	var progress: float = 1.0 - action_timer / maxf(action_duration, 0.001)
	var invulnerable: bool = progress >= iframe_start and progress <= iframe_end
	hurtbox.monitorable = not invulnerable


func _end_action() -> void:
	current_action = ACTION_NONE
	action_timer = 0.0
	if hurtbox != null:
		# Deferred: _end_action can run from a hit signal callback, and
		# changing an Area's monitorable state mid-signal is unsafe.
		hurtbox.set_deferred("monitorable", true)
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

	# A scripted walk (approaching a well) owns the capsule: drop the
	# player's input, but keep gravity, collision and facing running.
	if input_locked:
		input_dir = Vector2.ZERO
	elif Input.is_action_just_pressed("two_hand") and animator != null:
		# DS1 two-handed toggle: swaps the stance bank and the 4000-series
		# attack offsets, and disables the left-hand shield while active.
		animator.set_two_handed(not animator.is_two_handed())

	var blocking := _is_blocking()
	var direction := _get_move_direction(input_dir)

	if not input_locked:
		_process_dodge_input(delta, input_dir, direction)

	var acting := _update_action(delta, input_dir)
	_update_facing(direction, blocking, delta)
	_update_animation_modes(blocking, direction)

	# Root the capsule while an animation owns the whole body: stagger,
	# parry, attacks, item swap, or a damage reaction.
	var movement_locked := false
	if player_defense != null:
		movement_locked = (
			bool(player_defense.call("is_staggered"))
			or bool(player_defense.call("is_parrying"))
		)
	if animator != null and not movement_locked:
		movement_locked = animator.is_action_locked()

	if movement_locked or acting:
		if acting:
			# Dodge still controls its own movement.
			move_and_slide()
		else:
			velocity.x = 0.0
			velocity.z = 0.0
			is_sprinting = false
			move_and_slide()
		return

	_update_movement(direction, blocking, delta)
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
	return player_defense != null and bool(player_defense.call("is_blocking"))


## Facing rules, highest priority first:
## dodge > lock-on (always face the target) > shield > free movement.
##
## The important DS1 rule is the lock-on one: the body must keep facing
## the target while moving, even when strafing backwards or sideways.
## Facing the movement direction there is what made lock-on look wrong.
func _update_facing(direction: Vector3, blocking: bool, delta: float) -> void:
	if input_locked:
		var locked_weight := 1.0 - exp(-turn_speed * delta)
		model.rotation.y = lerp_angle(model.rotation.y, target_angle, locked_weight)
		return

	if current_action == ACTION_BACKSTEP:
		# Face opposite to travel, which is toward the enemy.
		target_angle = atan2(action_direction.x, action_direction.z)
	elif current_action == ACTION_ROLL:
		target_angle = atan2(-action_direction.x, -action_direction.z)
	elif _has_valid_lock_target():
		# Locked on, moving or not: keep the body on the target.
		target_angle = _lock_angle()
	elif blocking and direction.length() > 0.01:
		# Free blocking: turn toward the pressed direction.
		target_angle = atan2(-direction.x, -direction.z)
	elif direction.length() > 0.01:
		# Free movement: run toward the pressed direction.
		target_angle = atan2(-direction.x, -direction.z)

	var weight := 1.0 - exp(-turn_speed * delta)
	model.rotation.y = lerp_angle(model.rotation.y, target_angle, weight)


func _update_animation_modes(blocking: bool, direction: Vector3) -> void:
	if animator == null:
		return

	var locked_on := _has_valid_lock_target() and not blocking and not input_locked
	animator.set_lock_on(locked_on)

	if locked_on:
		animator.update_lock_on_locomotion(direction)

	if blocking:
		animator.update_shield_locomotion(direction)


func _current_speed(blocking: bool) -> float:
	if blocking:
		return walk_speed * float(player_defense.call("get_block_speed_multiplier"))
	if _has_valid_lock_target():
		return walk_speed
	if is_sprinting:
		return sprint_speed
	return jog_speed


func _update_movement(direction: Vector3, blocking: bool, delta: float) -> void:
	var speed := _current_speed(blocking)
	var target_velocity := direction * speed if direction.length_squared() > 0.001 else Vector3.ZERO

	var rate := acceleration if direction.length_squared() > 0.001 else deceleration
	if not is_on_floor():
		rate *= air_control

	var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(
		target_velocity, rate * delta
	)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
