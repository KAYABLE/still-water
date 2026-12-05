extends Node

# ==================================================
# COMBAT CONTROLLER
#
# Chooses the DS1 attack for the current situation and
# fires the animation for it:
#
#   R1 (rightAttack)      quick combo: 3000 -> 3001 -> 3002
#   R2 (shift + R1)       strong combo: 3300 -> 3301 -> 3310
#   while sprinting       running attack (3500)
#   after a roll          quick attack after evade (3900)
#   airborne              jumping attack (3600)
#   shift + RMB           shield bash (left-hand 5000 series)
#
# Two-handing swaps every attack to the 4000 (both hands)
# offsets. The clip ids come from the equipped
# WeaponAnimationStyle, so each weapon class swings its own
# animations with no per-weapon code.
#
# Damage windows are derived from the real clip length, so a
# greatsword commits for longer than a dagger instead of every
# weapon sharing one hand-tuned timer.
# ==================================================

const PlayerAnimatorScript = preload("res://Scripts/Player/player_animator.gd")

@export var weapon_path: NodePath = ^"../Model/Weapon/TestSword"
@export var defense_path: NodePath = ^"../PlayerDefense"
@export var animator_path: NodePath = ^"../Animator"
@export var equipment_visual_path: NodePath = ^"../EquipmentVisualController"
@export var equipment_path: NodePath = ^"../EquipmentController"

@export_group("Light Attack")
@export var light_damage: float = 25.0

@export_group("Heavy Attack")
@export var heavy_damage: float = 50.0

@export_group("Running Attack")
@export var running_damage: float = 40.0

@export_group("Rolling Attack")
@export var rolling_damage: float = 35.0

@export_group("Jumping Attack")
@export var jumping_damage: float = 45.0

@export_group("Kick")
@export var kick_damage: float = 8.0

@export_group("Shield Attack")
@export var shield_damage: float = 18.0

@export_group("Timing")

## Fraction of the clip spent winding up, striking and recovering.
## The active (damage) window is where the weapon hitbox is open.
@export_range(0.05, 0.8) var windup_ratio: float = 0.26
@export_range(0.05, 0.8) var active_ratio: float = 0.26

## Used only when a clip can't be found.
@export var fallback_duration: float = 0.7

## How long after an attack ends a new press continues the combo.
@export var combo_memory: float = 0.55

var attacking: bool = false
var attack_buffered: bool = false
var last_attack_name: String = ""

## Bumped by every new attack and by dodge-cancels, so the coroutine of
## an old swing can tell it no longer owns the body when it wakes up.
var _attack_token: int = 0
## True once the wind-up has finished and the swing has started. A dodge
## may cancel from here (active window or recovery), not during wind-up.
var _attack_window_open: bool = false

var _combo_kind: int = -1
var _combo_index: int = 0
var _combo_timer: float = 0.0

@onready var equipment_visual: Node = get_node_or_null(equipment_visual_path)
@onready var player_defense: Node = get_node_or_null(defense_path)
@onready var player_animator: PlayerAnimator = get_node_or_null(animator_path) as PlayerAnimator

# Resolved fresh for every attack: the equipped weapon can change
# while this node lives (item cycling).
var weapon: Node = null


func _ready() -> void:
	add_to_group("combat")


# The weapon is whatever EquipmentVisualController currently holds in
# the right hand; fall back to a statically placed weapon if present.
func _resolve_weapon() -> Node:
	if equipment_visual != null and equipment_visual.has_method("get_current_right_mesh"):
		var mesh: Node = equipment_visual.get_current_right_mesh()
		if mesh != null:
			return mesh
	return get_node_or_null(weapon_path)


func _process(delta: float) -> void:
	# The combo window only counts down between attacks. A long greatsword
	# swing must not expire its own follow-up window mid-clip.
	if not attacking and _combo_timer > 0.0:
		_combo_timer = maxf(0.0, _combo_timer - delta)
		if _combo_timer <= 0.0:
			_reset_combo()

	if Input.is_action_just_pressed("rightAttack"):
		if attacking:
			attack_buffered = true
		else:
			_start_selected_attack()
		return

	# Heavy shield attack: Shift held first, then RMB pressed.
	if player_defense != null:
		if (
			Input.is_action_just_pressed(player_defense.block_action)
			and Input.is_key_pressed(KEY_SHIFT)
			and not attacking
		):
			_start_attack(PlayerAnimatorScript.AttackKind.SHIELD)
			return

	if attack_buffered and not attacking:
		attack_buffered = false
		_start_selected_attack()


## Picks the attack that matches what the body is doing right now.
func _start_selected_attack() -> void:
	var player := get_parent()

	# Airborne: jumping attack.
	if player is CharacterBody3D and not (player as CharacterBody3D).is_on_floor():
		_start_attack(PlayerAnimatorScript.AttackKind.JUMPING)
		return

	# Rolling / backstep: the evade follow-up attack.
	var action: StringName = &""
	if player != null:
		action = StringName(player.get("current_action"))
	if action == &"ROLL":
		_start_attack(PlayerAnimatorScript.AttackKind.ROLLING)
		return
	if action == &"BACKSTEP":
		_start_attack(PlayerAnimatorScript.AttackKind.RUNNING)
		return

	# Sprinting: running attack.
	if player != null and bool(player.get("is_sprinting")):
		_start_attack(PlayerAnimatorScript.AttackKind.RUNNING)
		return

	if Input.is_key_pressed(KEY_SHIFT):
		_start_attack(PlayerAnimatorScript.AttackKind.HEAVY)
	else:
		_start_attack(PlayerAnimatorScript.AttackKind.LIGHT)


func _start_attack(kind: int) -> void:
	if attacking:
		return

	if player_animator == null:
		push_warning("CombatController: PlayerAnimator not found!")
		return

	weapon = _resolve_weapon()
	# Empty hands are a valid moveset: the fists clips still play, so the
	# character never freezes on a phantom weapon. Only the weapon's
	# damage windows are skipped when there is nothing in hand.
	var has_weapon := is_instance_valid(weapon) and weapon.has_method("begin_attack")

	var combo_index := _advance_combo(kind)
	var clip_length: float = player_animator.play_attack(kind, combo_index)
	if clip_length <= 0.0:
		clip_length = fallback_duration

	var windup: float = clip_length * windup_ratio
	var active_time: float = clip_length * active_ratio
	var recovery: float = maxf(0.0, clip_length - windup - active_time)

	var damage := _damage_for(kind)

	_attack_token += 1
	var token := _attack_token

	attacking = true
	attack_buffered = false
	_attack_window_open = false
	last_attack_name = _name_for(kind)
	_combo_timer = combo_memory

	print(last_attack_name, " ATTACK START")

	# Wind-up is committed: no roll until the swing actually starts.
	await _wait(windup)
	if token != _attack_token or not is_inside_tree():
		return

	if has_weapon and not is_instance_valid(weapon):
		attacking = false
		return

	if has_weapon:
		if "damage" in weapon:
			weapon.damage = damage
		weapon.begin_attack()

	_attack_window_open = true
	print(last_attack_name, " ACTIVE")

	await _wait(active_time)
	if token != _attack_token or not is_inside_tree():
		return

	if has_weapon and is_instance_valid(weapon):
		weapon.end_attack()

	print(last_attack_name, " RECOVERY (can buffer the next combo step)")

	# Recovery can be cut short by a buffered follow-up, which is what
	# makes quick attacks chain like DS1 instead of playing to the end.
	# A dodge cancel bumps the token and exits here without touching the
	# roll that now owns the capsule.
	var recovery_timer: float = 0.0
	while recovery_timer < recovery:
		if attack_buffered:
			break
		await get_tree().process_frame
		if token != _attack_token or not is_inside_tree():
			return
		recovery_timer += get_process_delta_time()

	attacking = false
	_attack_window_open = false
	_combo_timer = combo_memory
	print("ATTACK FINISHED")

	if attack_buffered:
		attack_buffered = false
		_start_selected_attack()


## A dodge may interrupt the attack once the swing has started. Rolling
## out during the wind-up would erase the commitment that makes an
## attack feel like a real choice, but recovery should never trap the
## player in place.
func can_cancel_attack() -> bool:
	return attacking and _attack_window_open


## Stops the current swing in place: closes the weapon hitbox, fades the
## attack pose and lets the dodge take the body. Safe to call when no
## attack is running.
func cancel_attack() -> void:
	if not attacking:
		return

	_attack_token += 1
	attacking = false
	attack_buffered = false
	_attack_window_open = false
	_reset_combo()

	if is_instance_valid(weapon) and weapon.has_method("end_attack"):
		weapon.end_attack()

	if player_animator != null:
		player_animator.fade_out_oneshot(&"AttackShot")


func _wait(seconds: float) -> void:
	if seconds <= 0.0:
		return
	await get_tree().create_timer(seconds).timeout


# ==================================================
# COMBO
# ==================================================

func _advance_combo(kind: int) -> int:
	if _combo_kind != kind or _combo_timer <= 0.0:
		_combo_kind = kind
		_combo_index = 0
	else:
		_combo_index += 1
	return _combo_index


func _reset_combo() -> void:
	_combo_kind = -1
	_combo_index = 0


func get_combo_index() -> int:
	return _combo_index


func _damage_for(kind: int) -> float:
	var base: float
	match kind:
		PlayerAnimatorScript.AttackKind.HEAVY:
			base = heavy_damage
		PlayerAnimatorScript.AttackKind.RUNNING:
			base = running_damage
		PlayerAnimatorScript.AttackKind.ROLLING:
			base = rolling_damage
		PlayerAnimatorScript.AttackKind.JUMPING:
			base = jumping_damage
		PlayerAnimatorScript.AttackKind.KICK:
			base = kick_damage
		PlayerAnimatorScript.AttackKind.SHIELD:
			base = shield_damage
		_:
			base = light_damage

	# Blacksmith work lives on the equipped WeaponData, so the smith's
	# reinforce/upgrade levels scale every attack this weapon swings.
	# Shield bashes follow the shield, not the right-hand weapon.
	if kind == PlayerAnimatorScript.AttackKind.SHIELD:
		return base

	var equipment := get_node_or_null(equipment_path)
	if equipment != null and equipment.has_method("get_active_right"):
		var item: Variant = equipment.call("get_active_right")
		if item is WeaponData:
			return base * item.damage_multiplier()
	return base


func _name_for(kind: int) -> String:
	match kind:
		PlayerAnimatorScript.AttackKind.HEAVY:
			return "HEAVY"
		PlayerAnimatorScript.AttackKind.RUNNING:
			return "RUNNING"
		PlayerAnimatorScript.AttackKind.ROLLING:
			return "ROLLING"
		PlayerAnimatorScript.AttackKind.JUMPING:
			return "JUMPING"
		PlayerAnimatorScript.AttackKind.KICK:
			return "KICK"
		PlayerAnimatorScript.AttackKind.SHIELD:
			return "SHIELD"
	return "LIGHT"
