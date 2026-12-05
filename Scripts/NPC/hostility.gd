class_name NPCHostility
extends Node

# ==================================================
# NPC HOSTILITY
#
# Turns a friendly NPC into a fightable character when
# the player hurts it (or when hostile_on_start is on).
# The NPC keeps its dialogue/merchant data; this node
# only adds the combat half:
#
# - health and a hurtbox (the player's weapon finds it
#   on collision layer 8, exactly like an enemy);
# - retaliation: it faces the player, closes distance
#   and swings with a real wind-up;
# - permanent death: it plays a death pose, stops
#   colliding and never comes back from a well. NPCs are
#   deliberately never added to `resurrectable`.
#
# It drives the NPC's own AnimationPlayer (the DS1 clip
# library the sitting animation already uses), so no
# second model, no Enemy proxy and no duplicated scene.
# ==================================================

signal health_changed(current: float, maximum: float)
signal became_hostile
signal died

@export_group("Combat")
@export var max_health: float = 120.0
@export var attack_damage: float = 18.0
@export var attack_range: float = 2.2
@export var chase_speed: float = 3.2
@export var turn_speed: float = 8.0

## Time from the start of the swing to the damage check.
@export var attack_windup: float = 0.42
@export var attack_recovery: float = 0.55
@export var attack_cooldown: float = 0.9

@export_group("Behaviour")
## Provoke the player on spawn. Leave off for merchants and story NPCs.
@export var hostile_on_start: bool = false

## Distance at which an already-hostile NPC starts chasing. A provoked
## NPC is already close, so this only stops a hostile_on_start guard
## from walking across the whole level.
@export var aggro_radius: float = 14.0

## Pearls paid when this NPC dies. 0 = a person, not a monster.
@export var pearl_reward: int = 0

@export_group("Wiring")
@export var animation_player_path: NodePath = ^"../Model/UAL1_Standard/AnimationPlayer"
@export var interaction_zone_path: NodePath = ^"../InteractionZone"
@export var hurtbox_path: NodePath = ^"../Hurtbox"

var health: float = 0.0

## True once provoked; from then on the NPC ignores interaction.
var hostile: bool = false
var dead: bool = false

var _actor: Node3D = null
var _anim: AnimationPlayer = null
var _zone: InteractionZone = null
var _hurtbox: Area3D = null
var _player: Node3D = null

var _attacking: bool = false
var _cooldown: float = 0.0
var _style: WeaponAnimationStyle = WeaponAnimationStyle.for_category(23)
var _gravity: float = float(
	ProjectSettings.get_setting("physics/3d/default_gravity")
)


func _ready() -> void:
	_actor = get_parent() as Node3D
	_anim = get_node_or_null(animation_player_path) as AnimationPlayer
	_zone = get_node_or_null(interaction_zone_path) as InteractionZone
	_hurtbox = get_node_or_null(hurtbox_path) as Area3D

	health = max_health
	_sync_actor_health()
	health_changed.emit(health, max_health)

	if hostile_on_start:
		become_hostile(false)


func is_hostile() -> bool:
	return hostile


func is_alive() -> bool:
	return not dead


# --------------------------------------------------
# Damage
# --------------------------------------------------

## Called by the NPC's Hurtbox when a swing lands. Only the player may
## hurt a person: enemy and NPC weapons are filtered out here, so a
## hostile NPC's blade passing through a bystander never wounds them or
## flips the bystander hostile toward the player.
func receive_hit(amount: float, source: Node = null) -> void:
	if not _is_player_source(source):
		return
	take_damage(amount)


func take_damage(amount: float) -> void:
	if dead or amount <= 0.0:
		return

	if not hostile:
		become_hostile(true)

	health = maxf(0.0, health - amount)
	_sync_actor_health()
	health_changed.emit(health, max_health)

	if health <= 0.0:
		die()


func become_hostile(_provoked: bool) -> void:
	if hostile or dead:
		return

	hostile = true

	# The prompt must vanish the moment they turn, or the player is
	# offered a friendly chat with someone mid-swing.
	if _zone != null:
		_zone.show_prompt = false
		_zone.monitoring = false

	# Lock-on looks for enemies by group and reads health on the target,
	# so mirror the purse-of-hit-points onto the root node.
	if _actor != null and not _actor.is_in_group(&"enemies"):
		_actor.add_to_group(&"enemies")

	_play_loop(_style.idle_clip(false))
	became_hostile.emit()


func die() -> void:
	if dead:
		return

	dead = true
	hostile = true
	_attacking = false
	_stop()

	if _zone != null:
		_zone.show_prompt = false
		_zone.monitoring = false

	if _hurtbox != null:
		_hurtbox.set_deferred("monitorable", false)

	# Stop being a world body, but keep the node for the corpse pose.
	if _actor is CharacterBody3D:
		var body := _actor as CharacterBody3D
		body.collision_layer = 0
		body.collision_mask = 0
		body.set_physics_process(false)
	elif _actor != null:
		_actor.set_physics_process(false)

	if _actor != null:
		_actor.remove_from_group(&"enemies")

	_play_death_pose()
	_award_pearls()
	health_changed.emit(0.0, max_health)
	died.emit()


# --------------------------------------------------
# Chase / attack
# --------------------------------------------------

func _physics_process(delta: float) -> void:
	if dead:
		return

	_cooldown = maxf(0.0, _cooldown - delta)

	if not hostile:
		return

	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group(&"player") as Node3D

	if _player == null or _is_player_dead():
		_stop()
		return

	var body := _actor as CharacterBody3D
	if body != null and not body.is_on_floor():
		body.velocity.y -= _gravity * delta
	elif body != null:
		body.velocity.y = 0.0

	if _attacking:
		_stop()
		_move(body)
		return

	var to_player := _player.global_position - _actor.global_position
	to_player.y = 0.0
	var distance := to_player.length()

	if distance > aggro_radius:
		_stop()
		_play_loop(_style.idle_clip(false))
		_move(body)
		return

	if distance > attack_range:
		_face(to_player)
		_play_loop(_style.run_clip(false))

		var direction := to_player.normalized()
		if body != null:
			body.velocity.x = direction.x * chase_speed
			body.velocity.z = direction.z * chase_speed
		else:
			_actor.global_position += direction * chase_speed * delta
	else:
		_stop()
		_play_loop(_style.idle_clip(false))
		if to_player.length_squared() > 0.0001:
			_face(to_player)

		if _cooldown <= 0.0:
			_attack()

	_move(body)


## Attack coroutine. Kept as a bare method (not awaited here) so the
## state flag can end the swing even if the target dies mid-windup.
func _attack() -> void:
	if _attacking or dead:
		return

	_attacking = true
	_cooldown = attack_windup + attack_recovery + attack_cooldown
	_play_once(_style.light_attack_clip(0, false))

	await get_tree().create_timer(attack_windup).timeout
	if dead or not hostile:
		_attacking = false
		return

	if _player != null and is_instance_valid(_player) and not _is_player_dead():
		var gap := _player.global_position - _actor.global_position
		gap.y = 0.0
		# A step back during the wind-up is a dodge, so re-check range.
		if gap.length() <= attack_range + 0.4:
			if _player.has_method("receive_hit"):
				_player.call("receive_hit", attack_damage, _actor)

	await get_tree().create_timer(attack_recovery).timeout
	_attacking = false


func _is_player_dead() -> bool:
	return _player != null and "dead" in _player and bool(_player.get("dead"))


## Walk the attacker's ancestors: the player's weapon sits under the
## player body, an enemy's under the enemy, and one NPC's under that
## NPC. A missing source keeps the old direct-damage path working.
func _is_player_source(source: Node) -> bool:
	if source == null:
		return true

	var node: Node = source
	while node != null:
		if node.is_in_group(&"player"):
			return true
		if node.is_in_group(&"enemies") or node.is_in_group(&"npc"):
			return false
		node = node.get_parent()

	return false


func _face(direction: Vector3) -> void:
	if direction.length_squared() < 0.0001:
		return

	var target_angle := atan2(-direction.x, -direction.z)
	_actor.rotation.y = lerp_angle(
		_actor.rotation.y,
		target_angle,
		1.0 - exp(-turn_speed * get_physics_process_delta_time())
	)


func _stop() -> void:
	if _actor is CharacterBody3D:
		var body := _actor as CharacterBody3D
		body.velocity.x = 0.0
		body.velocity.z = 0.0


func _move(body: CharacterBody3D) -> void:
	if body != null:
		body.move_and_slide()


func _sync_actor_health() -> void:
	if _actor != null:
		_actor.set("health", health)


# --------------------------------------------------
# Animation
# --------------------------------------------------

func _play_loop(clip: StringName) -> void:
	if _anim == null or clip == &"" or not _anim.has_animation(clip):
		return
	if _anim.current_animation == clip and _anim.is_playing():
		return
	_anim.play(clip)


func _play_once(clip: StringName) -> void:
	if _anim == null or clip == &"" or not _anim.has_animation(clip):
		return
	_anim.play(clip)
	_anim.seek(0.0, true)


func _play_death_pose() -> void:
	if _anim == null:
		return

	var clip := &""
	for animation_name in _anim.get_animation_list():
		if String(animation_name).ends_with("Death01"):
			clip = animation_name
			break

	if clip == &"":
		return

	var animation := _anim.get_animation(clip)
	if animation != null:
		animation.loop_mode = Animation.LOOP_NONE
	_anim.play(clip)
	_anim.seek(0.0, true)


# --------------------------------------------------
# Reward
# --------------------------------------------------

func _award_pearls() -> void:
	if pearl_reward <= 0:
		return

	var counter := get_tree().get_first_node_in_group(&"pearl_counter")
	if counter != null and counter.has_method("spawn_from_world"):
		counter.call(
			"spawn_from_world",
			_actor.global_position + Vector3.UP * 1.1,
			pearl_reward
		)
		return

	var player := get_tree().get_first_node_in_group(&"player")
	if player == null:
		return
	var inventory := player.get_node_or_null(^"Inventory")
	if inventory != null and inventory.has_method("add_pearls"):
		inventory.call("add_pearls", pearl_reward)
