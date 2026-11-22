extends Node

@export var weapon_path: NodePath = ^"../Model/Weapon/TestSword"
@export var defense_path: NodePath = ^"../PlayerDefense"
@export var animation_tree_path: NodePath = ^"../Model/UAL1_Standard/AnimationTree"
@export var equipment_visual_path: NodePath = ^"../EquipmentVisualController"

@export_group("Light Attack")
@export var light_damage: float = 25.0
@export var light_windup: float = 0.15
@export var light_active: float = 0.12
@export var light_recovery: float = 0.28

@export_group("Heavy Attack")
@export var heavy_damage: float = 50.0
@export var heavy_windup: float = 0.45
@export var heavy_active: float = 0.18
@export var heavy_recovery: float = 1.6

@export_group("Shield Attack")
@export var shield_damage: float = 18.0
@export var shield_windup: float = 0.12
@export var shield_active: float = 0.10
@export var shield_recovery: float = 0.75

var attacking: bool = false
var attack_buffered: bool = false
var last_attack_name: String = ""
var dbg_just_count: int = 0
var dbg_pressed: bool = false

@onready var equipment_visual: Node = get_node_or_null(equipment_visual_path)
@onready var player_defense: Node = get_node_or_null(defense_path)
@onready var animation_tree: AnimationTree = get_node_or_null(animation_tree_path)

# Resolved fresh for every attack: the equipped weapon can change
# while this node lives (item cycling).
var weapon: Node = null


# The weapon is whatever EquipmentVisualController currently holds in
# the right hand; fall back to a statically placed weapon if present.
func _resolve_weapon() -> Node:
	if equipment_visual != null and equipment_visual.has_method("get_current_right_mesh"):
		var mesh: Node = equipment_visual.get_current_right_mesh()
		if mesh != null:
			return mesh
	return get_node_or_null(weapon_path)


func _process(_delta: float) -> void:
	dbg_pressed = Input.is_action_pressed("rightAttack")
	if Input.is_action_just_pressed("rightAttack"):
		dbg_just_count += 1
		if attacking:
			attack_buffered = true

	if attacking:
		return

	# Heavy shield attack: Shift held first, then RMB pressed.
	var is_rmb_just_pressed := false
	if player_defense != null:
		is_rmb_just_pressed = Input.is_action_just_pressed(player_defense.block_action)
	if is_rmb_just_pressed and Input.is_key_pressed(KEY_SHIFT):
		attack(shield_damage, shield_windup, shield_active,
			shield_recovery, "SHIELD", &"HeavyShieldAttack")
		return

	var attack_action_pressed := (
		Input.is_action_just_pressed("rightAttack") or attack_buffered
	)

	if not attack_action_pressed:
		return

	attack_buffered = false

	var is_blocking: bool = (
		player_defense != null
		and player_defense.has_method("is_blocking")
		and bool(player_defense.is_blocking())
	)

	var is_shift_held: bool = Input.is_key_pressed(KEY_SHIFT)

	# While shielding, attack swings the sword with the shield held up.
	# Shift does nothing here; heavy shield is handled on the RMB edge above.
	if is_blocking:
		attack(light_damage, light_windup, light_active,
			light_recovery, "LIGHT", &"Sword_Attack")
	elif is_shift_held:
		attack(heavy_damage, heavy_windup, heavy_active,
			heavy_recovery, "HEAVY", &"HeavySwordAttack")
	else:
		attack(light_damage, light_windup, light_active,
			light_recovery, "LIGHT", &"Sword_Attack")


func attack(
	damage: float,
	windup: float,
	active_time: float,
	recovery: float,
	attack_name: String,
	animation_node: StringName = &"Sword_Attack"
) -> void:
	if attacking:
		return

	weapon = _resolve_weapon()
	if not is_instance_valid(weapon) or not weapon.has_method("begin_attack"):
		push_warning("CombatController: Weapon not found!")
		return

	attacking = true
	attack_buffered = false
	last_attack_name = attack_name

	print(attack_name, " ATTACK START")

	# One shared helper on the player fires every OneShot request.
	get_parent().play_oneshot(animation_node)

	# Windup (committed)
	await get_tree().create_timer(windup).timeout

	# Damage window (committed)
	if not is_instance_valid(weapon):
		attacking = false
		return

	if "damage" in weapon:
		weapon.damage = damage
	weapon.begin_attack()

	print(attack_name, " ACTIVE")

	await get_tree().create_timer(active_time).timeout

	if is_instance_valid(weapon):
		weapon.end_attack()

	print(attack_name, " RECOVERY (Can buffer next attack or cut recovery)")

	# Recovery window: if attack_buffered is set during recovery, cut recovery short ("cut animation in middle")
	var recovery_timer: float = 0.0
	while recovery_timer < recovery:
		if attack_buffered:
			print(attack_name, " RECOVERY UTTERLY CANCELLED / CUT SHORT")
			break
		await get_tree().process_frame
		recovery_timer += get_process_delta_time()

	attacking = false
	print("ATTACK FINISHED")

	# If buffered, immediately trigger next attack
	if attack_buffered:
		attack_buffered = false
		_process(0.0)
