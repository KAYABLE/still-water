extends Node

# ==================================================
# PLAYER DEFENSE (SHIELD BLOCK)
#
# Receives hits routed from the player's Hurtbox
# (see Hurtbox.apply_hit -> receive_hit). Decides
# full damage vs. blocked vs. guard break.
# ==================================================

# Direction order of the 8 outer points of the ShieldLocomotion
# blend space, which is also the clip order of a walk set
# (forward, back, left, right, then the four diagonals).
const BLOCK_WALK_DIRS: Array[Vector2] = [
	Vector2(0.0, 1.0),
	Vector2(0.0, -1.0),
	Vector2(-1.0, 0.0),
	Vector2(1.0, 0.0),
	Vector2(-0.7071, 0.7071),
	Vector2(0.7071, 0.7071),
	Vector2(-0.7071, -0.7071),
	Vector2(0.7071, -0.7071),
]

# First AnimID of every walk set: light 200, medium 300,
# heavy 310. Only the light set has diagonal clips.
const BLOCK_WALK_BASES: Array[int] = [200, 300, 310]
const BLOCK_WALK_LIGHT_BASE: int = 200
const BLOCK_WALK_DIAGONAL_BASE: int = 204

signal block_state_changed(is_blocking: bool)
signal blocked(amount: float)
signal guard_broken

@export var player_path: NodePath = ^".."
@export var health_path: NodePath = ^"../PlayerHealth"
@export var stamina_path: NodePath = ^"../PlayerStamina"
@export var shield_path: NodePath = ^"../Model/UAL1_Standard/Armature/GeneralSkeleton/LeftHandAttachment/TestSheild"
@export var animation_tree_path: NodePath = ^"../Model/UAL1_Standard/AnimationTree"

@export var block_action: StringName = &"leftAttack"
@export var block_arc_deg: float = 120.0
@export var stamina_cost_per_damage: float = 0.8
## Movement speed while blocking. 0 = the character stays put
## and only the legs animate through the 8-way blend space.
@export var block_move_speed_multiplier: float = 0.5
@export var guard_break_stagger_time: float = 0.5
@export var shield_blend_time: float = 0.15

@export_group("Block Animations")

## Idle blocking pose. Feeds the center of the ShieldLocomotion
## 8-way blend space and the upper-body Sword_Idle blend.
## Each entry must start with the clip id (e.g. "a00_0001 ...");
## add a line here to expose another clip from the library.
@export_enum(
	"a00_0005 Shield block",
	"a00_0001 Blocking with shield",
	"a00_0003 Blocking with greatshield",
	"a02_0001 Shield guard (set a02)",
	"a03_0001 Shield guard (set a03)",
	"a10_0001 Greatshield guard (set a10)",
	"a12_0001 Greatshield guard (set a12)",
	"a13_0001 Greatshield guard (set a13)",
	"a15_0001 Shield guard (set a15)"
)
var block_idle_animation: String = "a00_0005 Shield block"

## Walk clips used while blocking and moving (ShieldLocomotion).
## The medium and heavy sets only ship the four straight
## directions, so their diagonals fall back to the light set.
@export_enum(
	"Light (a00_02xx full 8-way):0",
	"Medium (a00_03xx):1",
	"Heavy (a00_031x):2"
)
var block_walk_set: int = 0

@export_group("Parry")
@export var parry_window_duration: float = 0.18
@export var parry_cooldown: float = 0.4

var player: Node3D
var model: Node3D
var health: Node
var stamina: Node
var shield: Node
var animation_tree: AnimationTree

var blocking: bool = false
var stagger_timer: float = 0.0
var parry_timer: float = 0.0
var parry_cooldown_timer: float = 0.0
var was_blocking: bool = false
var shield_blend: float = 0.0

# Cached short clip id -> full clip name map for the player's
# AnimationPlayer, built the first time a clip has to be resolved.
var _clip_lookup: Dictionary = {}
var _applied_idle: String = ""
var _applied_walk_set: int = -1


func _ready() -> void:
	player = get_node_or_null(player_path) as Node3D
	health = get_node_or_null(health_path)
	stamina = get_node_or_null(stamina_path)
	shield = get_node_or_null(shield_path)
	animation_tree = get_node_or_null(animation_tree_path)

	if player != null:
		model = player.get_node_or_null("Model")

	_apply_block_animations()


func _process(delta: float) -> void:
	_update_shield_blend(delta)
	_apply_block_animations_if_changed()

	if stagger_timer > 0.0:
		stagger_timer = maxf(0.0, stagger_timer - delta)

		# Guard break: block stays released for the whole stagger,
		# even while the block key is still held. Input is ignored
		# here, so blocking cannot re-engage until the stagger ends.
		return

	if parry_timer > 0.0:
		parry_timer = maxf(0.0, parry_timer - delta)

	if parry_cooldown_timer > 0.0:
		parry_cooldown_timer = maxf(0.0, parry_cooldown_timer - delta)

	var is_shift: bool = Input.is_key_pressed(KEY_SHIFT)
	var is_rmb: bool = Input.is_action_pressed(block_action)

	var has_stamina: bool = (
		stamina == null or float(stamina.get("stamina")) > 0.0
	)

	# Parry: release RMB while blocking was active (timed deflect).
	if was_blocking and not is_rmb and parry_cooldown_timer <= 0.0:
		parry_timer = parry_window_duration
		parry_cooldown_timer = parry_window_duration + parry_cooldown

		if player != null:
			player.play_oneshot(&"ShieldParryShot")

		print("PARRY WINDOW OPENED")

	# Blocking is ONLY active when RMB is held and Shift is NOT held
	if is_rmb and not is_shift and has_stamina and parry_timer <= 0.0:
		set_blocking(true)
	elif blocking:
		set_blocking(false)

	was_blocking = blocking


# ==================================================
# PUBLIC
# ==================================================

func is_blocking() -> bool:
	return blocking


func is_staggered() -> bool:
	return stagger_timer > 0.0


func get_block_speed_multiplier() -> float:
	return block_move_speed_multiplier if blocking else 1.0


func receive_hit(amount: float, source: Node = null) -> void:
	if parry_timer > 0.0:
		if source != null and is_instance_valid(source) and _is_source_in_front(source):
			parry_timer = 0.0
			var attacker := _get_attacker_from_source(source)
			if attacker != null and attacker.has_method("parry_stun"):
				attacker.parry_stun(1.0)

			blocked.emit(0.0)
			print("PARRY SUCCESSFUL!")
			return

	if not blocking:
		_take_full_damage(amount)
		return

	if source == null or not is_instance_valid(source):
		# Unknown origin: cannot confirm the hit is in front of the shield.
		_take_full_damage(amount)
		return

	if not _is_source_in_front(source):
		_take_full_damage(amount)
		return

	var cost: float = amount * stamina_cost_per_damage

	# spend() clamps stamina at 0 (never negative) and returns false
	# when the pool ends up empty -> guard break.
	if stamina == null or not bool(stamina.call("spend", cost)):
		_guard_break(amount)
		return

	blocked.emit(amount)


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
# INTERNAL
# ==================================================

func set_blocking(value: bool) -> void:
	if blocking == value:
		return

	blocking = value

	if shield != null and shield.has_method("set_blocking"):
		shield.call("set_blocking", value)

	if animation_tree:
		animation_tree.set("parameters/Sword_Idle/blend_amount", 1.0 if value else 0.0)

	if value:
		block_state_changed.emit(value)


func _update_shield_blend(delta: float) -> void:
	# Crossfade between normal locomotion (0) and the 8-way
	# shield locomotion blend space (1). Runs every frame so it
	# also finishes while staggered (block already released).
	if animation_tree == null:
		return

	var target := 1.0 if blocking else 0.0

	if absf(shield_blend - target) < 0.001:
		if shield_blend != target:
			shield_blend = target
			animation_tree.set("parameters/ShieldMode/blend_amount", shield_blend)
		return

	shield_blend = move_toward(
		shield_blend,
		target,
		delta / maxf(shield_blend_time, 0.001)
	)
	animation_tree.set("parameters/ShieldMode/blend_amount", shield_blend)


# ==================================================
# BLOCK ANIMATION SELECTION
# ==================================================
# Rewrites the animation referenced by the blend tree nodes so
# the inspector dropdowns pick the block pose and the walk set.
# Applied on ready and again whenever a dropdown changes, which
# also makes it possible to preview changes while playing.

func _apply_block_animations_if_changed() -> void:
	if (
		block_idle_animation == _applied_idle
		and block_walk_set == _applied_walk_set
	):
		return

	_apply_block_animations()


func _apply_block_animations() -> void:
	if animation_tree == null:
		return

	var blend_tree := animation_tree.tree_root as AnimationNodeBlendTree
	if blend_tree == null:
		return

	_applied_idle = block_idle_animation
	_applied_walk_set = block_walk_set

	var idle_clip := _resolve_clip(block_idle_animation)

	if idle_clip == &"":
		push_warning(
			"PlayerDefense: block idle animation '%s' not found in the AnimationPlayer"
			% block_idle_animation
		)
	else:
		# Upper-body block pose (Sword_Idle blend).
		var upper_body := blend_tree.get_node(&"SwordIdleAnim") as AnimationNodeAnimation
		if upper_body != null:
			upper_body.animation = idle_clip

	var shield_space := blend_tree.get_node(&"ShieldLocomotion") as AnimationNodeBlendSpace2D
	if shield_space == null:
		return

	var walk_base: int = BLOCK_WALK_BASES[
		clampi(block_walk_set, 0, BLOCK_WALK_BASES.size() - 1)
	]

	for i in shield_space.get_blend_point_count():
		var pos: Vector2 = shield_space.get_blend_point_position(i)
		var clip: StringName

		if pos.length_squared() < 0.0001:
			# Center point: standing still while blocking. An
			# unresolved idle already warned above.
			clip = idle_clip
		else:
			var walk_id := _walk_clip_id(pos, walk_base)
			clip = _resolve_clip(walk_id)

			if clip == &"":
				push_warning(
					"PlayerDefense: walk clip '%s' not found in the AnimationPlayer"
					% _walk_clip_id(pos, walk_base)
				)
				continue

		if clip == &"":
			continue

		var point := shield_space.get_blend_point_node(i) as AnimationNodeAnimation
		if point != null:
			point.animation = clip


func _walk_clip_id(pos: Vector2, walk_base: int) -> String:
	var direction := pos.normalized()
	var best := 0
	var best_dot := -2.0

	for i in BLOCK_WALK_DIRS.size():
		var d := direction.dot(BLOCK_WALK_DIRS[i])
		if d > best_dot:
			best_dot = d
			best = i

	var anim_id: int
	if best < 4 or walk_base == BLOCK_WALK_LIGHT_BASE:
		anim_id = walk_base + best
	else:
		# The medium/heavy sets only have straight directions,
		# so their diagonals come from the light set.
		anim_id = BLOCK_WALK_DIAGONAL_BASE + (best - 4)

	return "a00_%04d" % anim_id


func _resolve_clip(clip_id: String) -> StringName:
	var trimmed := clip_id.strip_edges()
	if trimmed.is_empty():
		return &""

	if _clip_lookup.is_empty():
		_build_clip_lookup()

	if _clip_lookup.has(trimmed):
		return _clip_lookup[trimmed]

	# Tolerate dropdown labels such as "a00_0001 Blocking with shield".
	var first_word := trimmed.split(" ")[0]
	if _clip_lookup.has(first_word):
		return _clip_lookup[first_word]

	var player_anim := _get_animation_player()
	if player_anim != null and player_anim.has_animation(trimmed):
		return StringName(trimmed)

	return &""


func _build_clip_lookup() -> void:
	_clip_lookup.clear()

	var player_anim := _get_animation_player()
	if player_anim == null:
		return

	for full_name in player_anim.get_animation_list():
		var full := String(full_name)
		var short := full.get_file()        # drops the library folder
		var parts := short.split("|")       # "DS1|c0000|a00_0001"
		# Key on the bare id so a descriptive name such as
		# "a00_0200 Walk forward" still matches the ids that
		# _walk_clip_id produces.
		var short_id := parts[parts.size() - 1].split(" ")[0]

		if not _clip_lookup.has(short_id):
			_clip_lookup[short_id] = full


func _get_animation_player() -> AnimationPlayer:
	if animation_tree != null:
		var anim_path: NodePath = animation_tree.anim_player

		if not anim_path.is_empty():
			var found := animation_tree.get_node_or_null(anim_path) as AnimationPlayer
			if found != null:
				return found

	if player != null:
		return player.get_node_or_null(
			"Model/UAL1_Standard/AnimationPlayer"
		) as AnimationPlayer

	return null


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


func _take_full_damage(amount: float) -> void:
	if health != null and health.has_method("take_damage"):
		health.call("take_damage", amount)


func _guard_break(amount: float) -> void:
	# Stamina is already clamped at 0 by spend(); pin it defensively.
	if stamina != null:
		stamina.set("stamina", 0.0)

	set_blocking(false)
	stagger_timer = guard_break_stagger_time

	guard_broken.emit()
	_take_full_damage(amount)
