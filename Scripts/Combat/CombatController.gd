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
@export_range(0.05, 0.8) var windup_ratio: float = 0.32
@export_range(0.05, 0.8) var active_ratio: float = 0.18

## Used only when a clip can't be found.
@export var fallback_duration: float = 0.7

## How long after an attack ends a new press continues the combo.
@export var combo_memory: float = 0.55

var attacking: bool = false
var attack_buffered: bool = false
var last_attack_name: String = ""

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

	weapon = _resolve_weapon()
	if not is_instance_valid(weapon) or not weapon.has_method("begin_attack"):
		push_warning("CombatController: Weapon not found!")
		return

	if player_animator == null:
		push_warning("CombatController: PlayerAnimator not found!")
		return

	var combo_index := _advance_combo(kind)
	var clip_length: float = player_animator.play_attack(kind, combo_index)
	if clip_length <= 0.0:
		clip_length = fallback_duration

	var windup: float = clip_length * windup_ratio
	var active_time: float = clip_length * active_ratio
	var recovery: float = maxf(0.0, clip_length - windup - active_time)

	var damage := _damage_for(kind)

	attacking = true
	attack_buffered = false
	last_attack_name = _name_for(kind)
	_combo_timer = combo_memory

	print(last_attack_name, " ATTACK START")

	# Windup (committed)
	await _wait(windup)

	if not is_instance_valid(weapon):
		attacking = false
		return

	if "damage" in weapon:
		weapon.damage = damage
	weapon.begin_attack()

	print(last_attack_name, " ACTIVE")

	await _wait(active_time)

	if is_instance_valid(weapon):
		weapon.end_attack()

	print(last_attack_name, " RECOVERY (can buffer the next combo step)")

	# Recovery can be cut short by a buffered follow-up, which is what
	# makes quick attacks chain like DS1 instead of playing to the end.
	var recovery_timer: float = 0.0
	while recovery_timer < recovery:
		if attack_buffered:
			break
		await get_tree().process_frame
		if not is_inside_tree():
			return
		recovery_timer += get_process_delta_time()

	attacking = false
	_combo_timer = combo_memory
	print("ATTACK FINISHED")

	if attack_buffered:
		attack_buffered = false
		_start_selected_attack()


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
	match kind:
		PlayerAnimatorScript.AttackKind.HEAVY:
			return heavy_damage
		PlayerAnimatorScript.AttackKind.RUNNING:
			return running_damage
		PlayerAnimatorScript.AttackKind.ROLLING:
			return rolling_damage
		PlayerAnimatorScript.AttackKind.JUMPING:
			return jumping_damage
		PlayerAnimatorScript.AttackKind.KICK:
			return kick_damage
		PlayerAnimatorScript.AttackKind.SHIELD:
			return shield_damage
	return light_damage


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
