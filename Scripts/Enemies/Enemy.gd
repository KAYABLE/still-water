extends CharacterBody3D

enum State { IDLE, CHASE, ATTACK, RETURN }

## Drop tier, not difficulty. Every enemy scene picks one and the
## pearl payout follows, so a stronger enemy costs the designer one
## enum change instead of a hand-typed number on every instance.
enum Rank { COMMON, ELITE, NAMED, BOSS }

const RANK_PEARLS := {
	Rank.COMMON: 12,
	Rank.ELITE: 45,
	Rank.NAMED: 160,
	Rank.BOSS: 600,
}

# Emitted on every health change so world-space UI (the health bar
# above the enemy's head) can follow along without this script
# knowing anything about it.
signal health_changed(current: float, maximum: float)

@export var max_health: float = 100.0

@export_group("Profile")
## Optional authored stat block. Its values replace the exports below
## in _ready(), so one scene can be reused for several enemy tiers.
@export var profile: EnemyProfile

@export_group("Rewards")
@export var rank: Rank = Rank.COMMON
## Pearls granted on death. Negative means use the rank's default.
@export var pearl_reward: int = -1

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

## Detection radius used only when there is no DetectionArea to query.
const DETECTION_FALLBACK_RANGE: float = 8.0

var _spawn_transform: Transform3D
var _spawn_layer: int = 0
var _spawn_mask: int = 0

const PICKUP_SCENE := preload("res://Scenes/Items/ItemPickup.tscn")

var gravity: float = float(
	ProjectSettings.get_setting("physics/3d/default_gravity")
)

var detection_area: Area3D
var navigation_agent: NavigationAgent3D


func _ready() -> void:
	_apply_profile()
	health = max_health
	health_changed.emit(health, max_health)
	add_to_group("enemies")
	add_to_group("resurrectable")
	home_position = global_position
	_spawn_transform = global_transform
	_spawn_layer = collision_layer
	_spawn_mask = collision_mask

	weapon = get_node_or_null(weapon_path)
	_apply_profile_weapon()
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
	if dead:
		return

	player = target
	target_in_range = true

	if state != State.ATTACK:
		state = State.CHASE


func _on_target_exited(target: Node3D) -> void:
	if dead:
		return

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

	# A killing blow during the wind-up must cancel the swing: a corpse
	# with physics off would otherwise still open its hitbox.
	if dead:
		return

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

	if dead:
		return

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

	_play_death_pose()
	_award_pearls()
	_drop_loot()
	print(name, " died.")


# --------------------------------------------------
# PROFILE
# --------------------------------------------------

## Copy an authored EnemyProfile over this instance's exports. No
## profile means the scene's own values are used unchanged.
func _apply_profile() -> void:
	if profile == null:
		return

	max_health = maxf(1.0, profile.max_health)
	attack_damage = profile.attack_damage
	attack_range = profile.attack_range
	chase_speed = profile.chase_speed
	rank = profile.rank
	pearl_reward = profile.pearl_reward


## Spawn the profile's weapon into the right hand, replacing whatever
## the scene placed there.
func _apply_profile_weapon() -> void:
	if profile == null or profile.weapon_scene == null:
		return

	var attach := get_node_or_null(NodePath(String(weapon_path).get_base_dir()))
	if attach == null:
		return

	var existing := get_node_or_null(weapon_path)
	if existing != null:
		existing.queue_free()

	var instance := profile.weapon_scene.instantiate()
	if instance == null:
		return
	instance.name = "ProfileWeapon"
	attach.add_child(instance)
	weapon = instance


## Drop the spawn point onto the floor. Enemy roots can sit well above
## the model's feet (the Dummy is a metre up), so a raw global_position
## would leave loot hovering.
func _ground_point(point: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state
	if space == null:
		return point

	var query := PhysicsRayQueryParameters3D.create(
		point + Vector3.UP * 2.0,
		point + Vector3.DOWN * 3.0,
		1
	)
	query.exclude = [get_rid()]
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return point

	var grounded: Vector3 = hit.position
	return grounded + Vector3.UP * 0.05


## Leave the profile's drops on the ground as pickups. One item per
## pickup, fanned around the corpse so stacks stay readable.
func _drop_loot() -> void:
	if profile == null or profile.drops.is_empty():
		return

	var world := get_tree().current_scene
	if world == null:
		return

	var count := profile.drops.size()
	for i in count:
		var item: Resource = profile.drops[i]
		if item == null:
			continue

		var pickup := PICKUP_SCENE.instantiate() as PickupZone
		if pickup == null:
			continue
		pickup.item = item
		pickup.quantity = 1
		world.add_child(pickup)

		var angle := TAU * float(i) / float(count)
		var target := global_position + Vector3(
			cos(angle) * 0.7,
			0.0,
			sin(angle) * 0.7
		)
		pickup.global_position = _ground_point(target)


## Pay the player for the kill. The purse lives on the player's
## Inventory node, the same one merchants spend from, so enemy income
## and merchant prices share a single balance.
##
## Resurrectable enemies pay every time they are put down: resting at a
## well refills the world, and the pearls with it. That is intended
## soulslike farming, not a double-payout bug.
func _award_pearls() -> void:
	var amount := pearl_reward if pearl_reward >= 0 else int(RANK_PEARLS[rank])
	if amount <= 0:
		return

	# The HUD owns the presentation: pearls fly from the corpse into the
	# purse and are credited as they land. Paying directly is only the
	# fallback for a scene without a HUD.
	var counter := get_tree().get_first_node_in_group(&"pearl_counter")
	if counter != null and counter.has_method("spawn_from_world"):
		counter.call("spawn_from_world", global_position + Vector3.UP * 1.1, amount)
		return

	var player := get_tree().get_first_node_in_group(&"player")
	if player == null:
		return

	var inventory := player.get_node_or_null(^"Inventory")
	if inventory == null or not inventory.has_method("add_pearls"):
		return

	inventory.call("add_pearls", amount)


## Switch the AnimationTree off and hold the death clip's last frame.
## The body stays where it fell until resurrect() stands it up; a ragdoll
## can replace this later without touching the death/corpse lifecycle.
func _play_death_pose() -> void:
	if animation_tree != null:
		animation_tree.active = false

	var player := _animation_player()
	if player == null:
		return

	var clip := _find_clip(player, "Death01")
	if clip == &"":
		return

	var anim := player.get_animation(clip)
	if anim != null:
		anim.loop_mode = Animation.LOOP_NONE
	player.play(clip)
	player.seek(0.0, true)


func _animation_player() -> AnimationPlayer:
	if animation_tree != null:
		# anim_player is relative to the AnimationTree, not the enemy.
		var path: NodePath = animation_tree.anim_player
		if not path.is_empty():
			var found := animation_tree.get_node_or_null(path) as AnimationPlayer
			if found != null:
				return found
	return get_node_or_null(^"Model/UAL1_Standard/AnimationPlayer") as AnimationPlayer


func _find_clip(player: AnimationPlayer, clip_id: String) -> StringName:
	for full_name in player.get_animation_list():
		if String(full_name).ends_with(clip_id):
			return full_name
	return &""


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

	attacking = false
	stunned_timer = 0.0
	cooldown = 0.0
	target_in_range = false
	_stop()

	# Put the death clip away before the tree takes the body back, then
	# reset the damage reactions so the character appears in a clean pose.
	var player := _animation_player()
	if player != null:
		player.stop()
	_clear_hit_reactions()
	if animation_tree:
		animation_tree.active = true
		animation_tree.set("parameters/Locomotion/blend_position", 0.0)

	# The player may already be standing inside the detection radius when
	# the well rest brings this character back. body_entered will not fire
	# again for an overlap it never left, so ask the area directly and
	# resume the chase instead of standing idle next to the player.
	if _player_in_detection():
		state = State.CHASE
		target_in_range = true
	else:
		state = State.IDLE

	set_physics_process(true)

	print(name, " resurrected.")
	return true


## True when the player is already overlapping the detection area.
## Falls back to a distance check when there is no area to query.
func _player_in_detection() -> bool:
	if detection_area != null:
		for body in detection_area.get_overlapping_bodies():
			if body.is_in_group(&"player"):
				player = body as Node3D
				return true
		return false

	return (
		player != null
		and is_instance_valid(player)
		and global_position.distance_to(player.global_position) <= DETECTION_FALLBACK_RANGE
	)


## Fades the damage-reaction one-shots out, so a resurrected enemy does
## not hold the pose from the hit that killed it.
func _clear_hit_reactions() -> void:
	if animation_tree == null:
		return
	for node_name in [
		&"HitReactBlock", &"HitReactFront", &"HitReactBack",
		&"HitReactLeft", &"HitReactRight", &"HitReactGuardBreak",
	]:
		animation_tree.set(
			"parameters/%s/request" % node_name,
			AnimationNodeOneShot.ONE_SHOT_REQUEST_FADE_OUT,
		)


func _fire_oneshot(node_name: StringName) -> void:
	if animation_tree:
		animation_tree.set(
			"parameters/%s/request" % node_name,
			AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE,
		)
