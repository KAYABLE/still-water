extends CharacterBody3D

enum State { IDLE, CHASE, ATTACK, RETURN }

# Emitted on every health change so world-space UI (the health bar
# above the enemy's head) can follow along without this script
# knowing anything about it.
signal health_changed(current: float, maximum: float)

@export var max_health: float = 100.0

@export_group("Detection")
@export var detection_area_path: NodePath = ^"DetectionArea"
@export var navigation_agent_path: NodePath = ^"NavigationAgent3D"

@export_group("Chase")
@export var chase_speed: float = 3.5
@export var return_speed: float = 3.0
@export var home_tolerance: float = 0.3

@export_group("Attack")
@export var weapon_path: NodePath = ^"Model/UAL1_Standard/Armature/GeneralSkeleton/RightHandAttachment/TestSword"
@export var animation_tree_path: NodePath = ^"Model/UAL1_Standard/AnimationTree"
@export var attack_name: String = "LIGHT"
@export var attack_damage: float = 15.0
@export var attack_range: float = 2.5
@export var attack_cooldown: float = 1.5
@export var attack_windup: float = 0.35
@export var attack_active: float = 0.15
@export var attack_recovery: float = 0.4
@export var turn_speed: float = 6.0

var health: float
var weapon: Node3D
var animation_tree: AnimationTree
var player: Node3D
var cooldown: float = 0.0
var attacking: bool = false
var stunned_timer: float = 0.0

var state: State = State.IDLE
var home_position: Vector3
var target_in_range: bool = false

# ---------- Death / resurrection ----------
# Dead characters stay in the tree rather than queue_free()'d, so resting
# at a well can put them back. Freeing on death would leave nothing to
# restore and would silently drop them out of the resurrectable group.

## True from death until resurrect() stands this character back up.
var dead: bool = false

## How long the body stays visible after death before it is hidden.
## Purely cosmetic: it reads as a kill for a beat, then clears the
## world so a corpse isn't left standing where you can't interact.
@export var corpse_duration: float = 1.5

var _spawn_transform: Transform3D
var _spawn_layer: int = 0
var _spawn_mask: int = 0

var gravity: float = float(
	ProjectSettings.get_setting("physics/3d/default_gravity")
)

var detection_area: Area3D
var navigation_agent: NavigationAgent3D


func _ready() -> void:
	health = max_health
	health_changed.emit(health, max_health)
	add_to_group("enemies")
	add_to_group("resurrectable")
	home_position = global_position
	_spawn_transform = global_transform
	_spawn_layer = collision_layer
	_spawn_mask = collision_mask

	weapon = get_node_or_null(weapon_path)
	animation_tree = get_node_or_null(animation_tree_path)
	player = get_tree().get_first_node_in_group("player")

	detection_area = get_node_or_null(detection_area_path)
	if detection_area != null:
		detection_area.connect("target_entered", _on_target_entered)
		detection_area.connect("target_exited", _on_target_exited)

	navigation_agent = get_node_or_null(navigation_agent_path)


func _physics_process(delta: float) -> void:
	if stunned_timer > 0.0:
		stunned_timer = maxf(0.0, stunned_timer - delta)
		_stop()
		_apply_gravity(delta)
		move_and_slide()
		return

	cooldown = maxf(0.0, cooldown - delta)
	_apply_gravity(delta)

	if player == null or not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("player")

	if attacking:
		_stop()
		move_and_slide()
		return

	match state:
		State.CHASE:
			_chase(delta)
		State.RETURN:
			_return_home(delta)
		_:
			_idle()

	if animation_tree:
		var speed := velocity.length()
		var target_blend := 0.0
		if speed > 0.5:
			target_blend = 5.0
		animation_tree.set("parameters/Locomotion/blend_position", target_blend)

	move_and_slide()


# ==================================================
# DETECTION SIGNALS
# ==================================================

func _on_target_entered(target: Node3D) -> void:
	player = target
	target_in_range = true

	if state != State.ATTACK:
		state = State.CHASE


func _on_target_exited(target: Node3D) -> void:
	if target != player:
		return

	target_in_range = false

	if state != State.ATTACK:
		state = State.RETURN


# ==================================================
# STATES
# ==================================================

func _idle() -> void:
	_stop()


func _chase(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		state = State.RETURN
		return

	var to_player := player.global_position - global_position
	to_player.y = 0.0

	_face_direction(to_player, delta)

	if to_player.length() <= attack_range:
		_stop()

		if cooldown <= 0.0 and weapon != null and is_instance_valid(weapon):
			_attack()

		return

	_move_toward(player.global_position, chase_speed, delta)


func _return_home(delta: float) -> void:
	var to_home := home_position - global_position
	to_home.y = 0.0

	if to_home.length() <= home_tolerance:
		_stop()
		state = State.IDLE
		return

	_face_direction(to_home, delta)
	_move_toward(home_position, return_speed, delta)


# ==================================================
# MOVEMENT
# ==================================================

func _move_toward(target: Vector3, speed: float, delta: float) -> void:
	var destination := target

	# Use pathfinding when a navigation agent is present and has a path.
	# Falls back to direct steering otherwise (e.g. no navmesh baked yet).
	if navigation_agent != null:
		navigation_agent.target_position = target

		if not navigation_agent.is_navigation_finished():
			destination = navigation_agent.get_next_path_position()

	var direction := destination - global_position
	direction.y = 0.0

	if direction.length_squared() < 0.0001:
		_stop()
		return

	direction = direction.normalized()

	velocity.x = direction.x * speed
	velocity.z = direction.z * speed


func _face_direction(direction: Vector3, delta: float) -> void:
	direction.y = 0.0

	if direction.length_squared() < 0.0001:
		return

	var target_angle := atan2(-direction.x, -direction.z)
	rotation.y = lerp_angle(
		rotation.y,
		target_angle,
		1.0 - exp(-turn_speed * delta)
	)


func _stop() -> void:
	velocity.x = 0.0
	velocity.z = 0.0


func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = 0.0


# ==================================================
# ATTACK
# ==================================================

func _attack() -> void:
	if weapon == null or not is_instance_valid(weapon):
		return

	attacking = true
	state = State.ATTACK
	cooldown = attack_windup + attack_active + attack_recovery + attack_cooldown

	if animation_tree:
		var anim_node := "Sword_Attack"
		if attack_name == "HEAVY":
			anim_node = "HeavySwordAttack"
		animation_tree.set("parameters/%s/request" % anim_node, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)

	if weapon.has_method("play_windup"):
		weapon.play_windup(attack_name, attack_windup)

	await get_tree().create_timer(attack_windup).timeout

	if not is_instance_valid(weapon):
		attacking = false
		state = State.RETURN
		return

	weapon.damage = attack_damage
	weapon.begin_attack()

	if weapon.has_method("play_strike"):
		weapon.play_strike(attack_name, attack_active)

	await get_tree().create_timer(attack_active).timeout

	if is_instance_valid(weapon):
		weapon.end_attack()

		if weapon.has_method("play_recovery"):
			weapon.play_recovery(attack_recovery)

	await get_tree().create_timer(attack_recovery).timeout

	attacking = false
	state = State.CHASE if target_in_range else State.RETURN


func parry_stun(duration: float) -> void:
	attacking = false
	stunned_timer = duration
	state = State.CHASE
	if weapon != null and is_instance_valid(weapon) and weapon.has_method("end_attack"):
		weapon.end_attack()
	_fire_oneshot(&"HitReactGuardBreak")
	print(name, " was PARRIED and stunned for ", duration, "s!")

func take_damage(amount: float) -> void:
	if dead:
		return

	health = maxf(0.0, health - amount)
	_fire_oneshot(&"HitReactFront")
	health_changed.emit(health, max_health)
	print(name, " took ", amount, " damage. HP: ", health)

	if health <= 0.0:
		die()


func die() -> void:
	if dead:
		return
	dead = true
	attacking = false
	state = State.IDLE
	target_in_range = false
	_stop()

	# Stop being a body in the world, but do not free the node: it is the
	# thing resting at a well will restore.
	collision_layer = 0
	collision_mask = 0
	set_physics_process(false)

	if weapon != null and is_instance_valid(weapon) and weapon.has_method("end_attack"):
		weapon.end_attack()

	print(name, " died.")

	if corpse_duration <= 0.0:
		visible = false
	else:
		var timer := get_tree().create_timer(corpse_duration)
		timer.timeout.connect(_hide_if_still_dead)


func _hide_if_still_dead() -> void:
	if dead:
		visible = false


## Put this character back at its spawn point with full health. Called
## by WellZone on rest. Returns true only when something was restored,
## so callers can count the dead they brought back.
func resurrect() -> bool:
	if not dead:
		return false

	dead = false
	global_transform = _spawn_transform
	collision_layer = _spawn_layer
	collision_mask = _spawn_mask
	visible = true

	health = max_health
	health_changed.emit(health, max_health)

	state = State.IDLE
	attacking = false
	stunned_timer = 0.0
	cooldown = 0.0
	target_in_range = false
	_stop()
	set_physics_process(true)

	print(name, " resurrected.")
	return true


func _fire_oneshot(node_name: StringName) -> void:
	if animation_tree:
		animation_tree.set(
			"parameters/%s/request" % node_name,
			AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE,
		)
