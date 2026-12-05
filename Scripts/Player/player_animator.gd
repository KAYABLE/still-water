class_name PlayerAnimator
extends Node

# ==================================================
# PLAYER ANIMATOR
#
# The single owner of the player's AnimationTree.
# The controller (player.gd) only decides *what* is
# happening; this node decides how it looks:
#
# - the whole DS1 animation graph is generated from the
#   equipped WeaponAnimationStyle (see
#   PlayerAnimationBuilder), so every weapon class gets
#   its own idle / walk / jog / run / attacks without a
#   hand-authored tree per weapon;
# - locomotion blend is driven by the capsule's real
#   speed, so it eases up while accelerating and back
#   down while stopping instead of popping between
#   idle / jog / run;
# - one-shot requests and dodge clip lengths;
# - attacks, parries, shield block mode (1H and 2H);
# - which full-body action currently owns the body, so
#   the controller can root the capsule while a hit
#   reaction or attack plays.
# ==================================================

enum AttackKind {
	LIGHT,      # quick combo, right hand (or both hands)
	HEAVY,      # strong combo
	RUNNING,    # running attack (also the backstep attack in DS1)
	ROLLING,    # quick attack after a dodge
	JUMPING,    # jumping attack
	KICK,       # guard-breaking kick
	SHIELD,     # shield bash from a shield in the left hand
}

# Full-body one-shots that should root the capsule.
const FULL_BODY_ACTIONS: Array[StringName] = [
	&"AttackShot",
	&"ParryShot",
	&"SwapShot",
]

# Damage reactions. They are also full-body actions, but are kept
# separate so the controller can react differently (e.g. later add
# knockback) without changing the attack list.
const HIT_REACTIONS: Array[StringName] = [
	&"HitReactBlock",
	&"HitReactFront",
	&"HitReactBack",
	&"HitReactLeft",
	&"HitReactRight",
	&"HitReactGuardBreak",
]

@export var animation_tree_path: NodePath = ^"../Model/UAL1_Standard/AnimationTree"
@export var model_path: NodePath = ^"../Model"

@export_group("Weapon Style")

## Used until the equipment controller pushes the equipped weapon's
## real style. 23 = Straight Sword.
@export var default_style_category: int = 23

@export_group("Locomotion")

## Blend-space position of the run / sprint clip. The blend space's
## points are Idle (0), Jog (5) and Run (8), which match the default
## walk/jog/sprint speeds on the Player, so real speed maps directly.
@export var max_blend_speed: float = 8.0

## How fast the blend follows the capsule speed. Higher is snappier;
## lower lets the pose lag a little for a softer start/stop.
@export var blend_smoothing: float = 14.0

## Speed under which the character is considered standing still.
@export var idle_speed_threshold: float = 0.1

@export_group("Lock On")

## How quickly the body crossfades between free-running locomotion and
## the 8-way locked-on strafe set.
@export var lock_on_blend_time: float = 0.16

@export_group("Block")

## How quickly the body crossfades into the shield locomotion set.
@export var shield_blend_time: float = 0.15

var _tree: AnimationTree
var _model: Node3D

var _style: WeaponAnimationStyle
var _attack_anim: AnimationNodeAnimation
var _parry_anim: AnimationNodeAnimation

var _two_handed: bool = false
var _shield_greatshield: bool = false
var _shield_right_handed: bool = false
var _shield_can_parry: bool = true
var _blocking: bool = false

## Smoothed blend value actually sent to the tree.
var _blend: float = 0.0

## >= 0 while a scripted walk (approaching a well) drives the blend.
## -1 means "use real capsule speed".
var _scripted_blend: float = -1.0

## Set when the death clip takes over the AnimationPlayer. The tree is
## switched off and nothing else should drive the body afterwards.
var _dead: bool = false

## 0 = free locomotion, 1 = locked-on strafe set. Smoothed here so a
## lock-on toggle never pops the body into a different pose.
var _lock_on_blend: float = 0.0
var _lock_on_target: float = 0.0

## Smoothed 0..1 weight of the shield locomotion set.
var _shield_blend: float = 0.0

## Last 8-way inputs, re-applied after a style change rebuilds the tree.
var _strafe_direction: Vector2 = Vector2.ZERO
var _shield_direction: Vector2 = Vector2.ZERO


func _ready() -> void:
	_tree = get_node_or_null(animation_tree_path) as AnimationTree
	_model = get_node_or_null(model_path) as Node3D

	if _style == null:
		_style = WeaponAnimationStyle.for_category(default_style_category)

	_rebuild_tree()

	if _tree != null:
		_tree.active = true


func _physics_process(delta: float) -> void:
	if _tree == null or _dead:
		return

	# Runs as a child of the Player, so `velocity` here is already the
	# post-move_and_slide value for this frame.
	var target: float = _scripted_blend if _scripted_blend >= 0.0 else _speed_blend()
	var weight: float = 1.0 - exp(-blend_smoothing * delta)
	_blend = lerpf(_blend, target, weight)
	_tree.set("parameters/Locomotion/blend_position", _blend)

	# Crossfade free locomotion <-> locked-on strafe set.
	var mode_step: float = delta / maxf(lock_on_blend_time, 0.001)
	_lock_on_blend = move_toward(_lock_on_blend, _lock_on_target, mode_step)
	_tree.set("parameters/LockOnMode/blend_amount", _lock_on_blend)

	# Crossfade free locomotion <-> shield locomotion set.
	var shield_target: float = 1.0 if _blocking else 0.0
	var shield_step: float = delta / maxf(shield_blend_time, 0.001)
	if absf(_shield_blend - shield_target) < shield_step:
		_shield_blend = shield_target
	else:
		_shield_blend = move_toward(_shield_blend, shield_target, shield_step)
	_tree.set("parameters/ShieldMode/blend_amount", _shield_blend)
	_tree.set("parameters/Sword_Idle/blend_amount", 1.0 if _blocking else 0.0)


# ==================================================
# WEAPON STYLE / TREE
# ==================================================

## Called by EquipmentVisualController when the right-hand weapon
## changes. Rebuilds the graph with the new style's clips, carrying
## the current blend values across so nothing pops.
func apply_weapon_style(style: WeaponAnimationStyle) -> void:
	if style == null:
		return
	if _style != null and _style.category == style.category:
		return
	_style = style
	_rebuild_tree()


func set_two_handed(value: bool) -> void:
	if _two_handed == value:
		return
	_two_handed = value
	_rebuild_tree()


func is_two_handed() -> bool:
	return _two_handed


## Fades every damage-reaction clip out at once. Called when a dodge
## cancels a hit reaction, so the roll starts from its own first frame
## instead of waiting for the hit pose to finish. The cancelled flag
## keeps the fading clip from re-locking the capsule while it fades.
var _hit_reaction_cancelled: bool = false


func cancel_hit_reactions() -> void:
	if _tree == null:
		return
	_hit_reaction_cancelled = true
	for node_name in HIT_REACTIONS:
		_tree.set(
			"parameters/%s/request" % node_name,
			AnimationNodeOneShot.ONE_SHOT_REQUEST_FADE_OUT
		)


## Pushed by the equipment / defense system so block clips match the
## equipped shield. Greatshields use the greatshield pose, a shield in
## the right hand (or two-handed) uses the a15 Two-Handed Shield set.
func set_shield_state(greatshield: bool, can_parry: bool, right_handed: bool) -> void:
	if (
		_shield_greatshield == greatshield
		and _shield_can_parry == can_parry
		and _shield_right_handed == right_handed
	):
		return

	_shield_greatshield = greatshield
	_shield_can_parry = can_parry
	_shield_right_handed = right_handed
	_apply_block_clips()


func can_parry() -> bool:
	return _shield_can_parry


func get_style() -> WeaponAnimationStyle:
	return _style


func _rebuild_tree() -> void:
	var player := _get_animation_player()
	if _tree == null or player == null or _style == null:
		return

	var root := PlayerAnimationBuilder.build(
		_style,
		player,
		_shield_greatshield,
		_two_handed,
		_two_handed or _shield_right_handed
	)
	_tree.tree_root = root
	_tree.active = true

	_attack_anim = _tree_node(root, &"AttackAnim") as AnimationNodeAnimation
	_parry_anim = _tree_node(root, &"ParryAnim") as AnimationNodeAnimation

	_hit_reaction_cancelled = false
	_apply_strafe_time_scale()
	_reapply_state()


## The locked-on set is authored at walking pace, except the forward
## point which uses the native jog clip. Both are time-scaled to the
## lock-on speed: the jog against jog speed, the strafe clips against
## walk speed. Idle (point 0) is left alone.
func _apply_strafe_time_scale() -> void:
	if _tree == null:
		return

	var root := _tree.tree_root as AnimationNodeBlendTree
	if root == null or not root.has_node(&"StrafeLocomotion"):
		return

	var space := root.get_node(&"StrafeLocomotion") as AnimationNodeBlendSpace2D
	var anim_player := _get_animation_player()
	if space == null or anim_player == null:
		return

	var walk_ratio := _lock_on_speed_ratio()
	var jog_ratio := _jog_speed_ratio()

	for i in range(1, space.get_blend_point_count()):
		var ratio := jog_ratio if i == 1 else walk_ratio
		if ratio <= 1.01:
			continue

		var point := space.get_blend_point_node(i) as AnimationNodeAnimation
		if point == null:
			continue
		var clip: StringName = point.animation
		if clip == &"" or not anim_player.has_animation(clip):
			continue
		var length := anim_player.get_animation(clip).length
		if length <= 0.0:
			continue
		point.use_custom_timeline = true
		# Stretch the whole clip over the shorter timeline and keep it
		# looping. Without both, Godot plays only the first
		# timeline_length seconds and freezes on the last pose, which
		# reads as "locked on but standing still".
		point.stretch_time_scale = true
		point.loop_mode = Animation.LOOP_LINEAR
		point.timeline_length = length / ratio


## How much faster the locked-on strafe clips must play to match the
## player's lock-on speed. Falls back to 1.0 (normal speed) when the
## speeds are not available.
func _lock_on_speed_ratio() -> float:
	return _speed_ratio(&"walk_speed")


## Forward lock-on plays the jog clip, so it follows the jog's pace
## instead of the walk's.
func _jog_speed_ratio() -> float:
	return _speed_ratio(&"jog_speed")


func _speed_ratio(reference_property: StringName) -> float:
	var body := get_parent()
	if body == null:
		return 1.0

	var reference: Variant = body.get(reference_property)
	var lock_speed: Variant = body.get("lock_on_speed")
	if typeof(reference) != TYPE_FLOAT and typeof(reference) != TYPE_INT:
		return 1.0
	if typeof(lock_speed) != TYPE_FLOAT and typeof(lock_speed) != TYPE_INT:
		return 1.0
	if float(reference) <= 0.0:
		return 1.0

	return clampf(float(lock_speed) / float(reference), 1.0, 3.0)


func _apply_block_clips() -> void:
	if _tree == null:
		return
	var root := _tree.tree_root as AnimationNodeBlendTree
	PlayerAnimationBuilder.apply_block_clips(
		root,
		_style,
		_get_animation_player(),
		_shield_greatshield,
		_two_handed or _shield_right_handed
	)


## Restores live blend values after a rebuild; a new tree starts from
## its defaults, and dropping these would snap the character to idle.
func _reapply_state() -> void:
	if _tree == null:
		return

	_tree.set("parameters/Locomotion/blend_position", _blend)
	_tree.set("parameters/ShieldLocomotion/blend_position", _shield_direction)
	_tree.set("parameters/StrafeLocomotion/blend_position", _strafe_direction)
	_tree.set("parameters/LockOnMode/blend_amount", _lock_on_blend)
	_tree.set("parameters/ShieldMode/blend_amount", _shield_blend)
	_tree.set("parameters/Sword_Idle/blend_amount", 1.0 if _blocking else 0.0)


# ==================================================
# MOVEMENT -> BLEND
# ==================================================

## Real horizontal speed mapped onto the blend space. Because the
## points sit at 0 / 5 / 8, this is a straight mapping: accelerating
## from a stand still passes through partial idle/jog poses, and
## stopping eases back down the same way instead of snapping to idle.
func _speed_blend() -> float:
	var body := get_parent() as CharacterBody3D
	if body == null:
		return 0.0

	var speed: float = Vector2(body.velocity.x, body.velocity.z).length()
	if speed <= idle_speed_threshold:
		return 0.0

	return clampf(speed, 0.0, max_blend_speed)


## Used by the controller while it walks the player somewhere on a
## script (the capsule is moved directly, so it has no velocity).
## Pass active=false to hand the blend back to real speed.
func set_scripted_walk(active: bool, blend: float = 0.0) -> void:
	_scripted_blend = maxf(blend, 0.0) if active else -1.0


## 8-way shield locomotion. `direction` is the world-space movement
## direction; it is converted into model-local axes here because the
## blend space expects +x = right, +y = forward.
func update_shield_locomotion(direction: Vector3) -> void:
	if _tree == null:
		return
	_shield_direction = _model_local(direction)
	_tree.set("parameters/ShieldLocomotion/blend_position", _shield_direction)


## Toggle the locked-on strafe set. It fades in/out over
## `lock_on_blend_time`, so entering and leaving lock-on is smooth.
func set_lock_on(active: bool) -> void:
	_lock_on_target = 1.0 if active else 0.0


## 8-way locked-on movement: same convention as the shield blend,
## model-local +x = right, +y = forward. The body keeps facing the
## target, so pressing left plays the walk-left clip instead of
## running forward while sliding sideways.
func update_lock_on_locomotion(direction: Vector3) -> void:
	if _tree == null:
		return
	_strafe_direction = _model_local(direction)
	_tree.set("parameters/StrafeLocomotion/blend_position", _strafe_direction)


func _model_local(direction: Vector3) -> Vector2:
	if _model == null:
		return Vector2.ZERO

	var right_axis: Vector3 = _model.global_basis.x
	var forward_axis: Vector3 = -_model.global_basis.z

	if right_axis.length_squared() < 0.0001 or forward_axis.length_squared() < 0.0001:
		return Vector2.ZERO

	return Vector2(
		right_axis.normalized().dot(direction),
		forward_axis.normalized().dot(direction)
	)


# ==================================================
# BLOCK
# ==================================================

## Raise or lower the shield. The ShieldMode blend fades over
## `shield_blend_time`, and the upper-body block pose rides on top of
## whatever the legs are doing.
func set_blocking(value: bool) -> void:
	_blocking = value
	if _tree != null:
		_tree.set("parameters/Sword_Idle/blend_amount", 1.0 if value else 0.0)


func is_blocking() -> bool:
	return _blocking


# ==================================================
# ACTION STATE
# ==================================================

## True while a full-body action (attack, parry, swap or hit
## reaction) owns the pose. The controller roots the capsule for as
## long as this is true so feet never play a standing pose while the
## body slides across the floor.
func is_action_locked() -> bool:
	return _any_active(FULL_BODY_ACTIONS) or is_hit_reacting()


func is_hit_reacting() -> bool:
	if _hit_reaction_cancelled:
		return false
	return _any_active(HIT_REACTIONS)


func is_attacking() -> bool:
	return is_oneshot_active(&"AttackShot")


func is_parrying() -> bool:
	return is_oneshot_active(&"ParryShot")


func _any_active(node_names: Array[StringName]) -> bool:
	if _tree == null:
		return false

	for node_name in node_names:
		var active: Variant = _tree.get("parameters/%s/active" % node_name)
		if active != null and bool(active):
			return true

	return false


# ==================================================
# ATTACKS
# ==================================================

## Plays the DS1 clip for this attack kind and combo step. Returns the
## clip length in seconds, so combat timing can follow the animation
## instead of guessing. combo_index repeats within the attack family.
func play_attack(kind: AttackKind, combo_index: int = 0) -> float:
	if _tree == null or _attack_anim == null:
		return 0.0

	var clip := attack_clip(kind, combo_index)
	if clip == &"":
		return 0.0

	_attack_anim.animation = clip
	_tree.set(
		"parameters/AttackShot/request",
		AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE
	)

	return get_attack_length(kind, combo_index)


## Resolved clip for an attack, honouring two-handed stance and the
## class's available variants.
func attack_clip(kind: AttackKind, combo_index: int = 0) -> StringName:
	if _style == null:
		return &""

	var two := _two_handed

	match kind:
		AttackKind.LIGHT:
			return _resolve(PlayerAnimationBuilder._pick(_get_animation_player(), [
				_style.light_attack_clip(combo_index, two),
				_style.light_attack_clip(0, two),
			]))
		AttackKind.HEAVY:
			return _resolve(PlayerAnimationBuilder._pick(_get_animation_player(), [
				_style.heavy_attack_clip(combo_index, two),
				_style.heavy_attack_clip(0, two),
			]))
		AttackKind.RUNNING:
			return _resolve(PlayerAnimationBuilder._pick(_get_animation_player(), [
				_style.running_attack_clip(two),
				_style.running_attack_clip(false),
				_style.light_attack_clip(0, two),
			]))
		AttackKind.ROLLING:
			return _resolve(PlayerAnimationBuilder._pick(_get_animation_player(), [
				_style.rolling_attack_clip(two),
				_style.rolling_attack_clip(false),
				_style.light_attack_clip(0, two),
			]))
		AttackKind.JUMPING:
			return _resolve(PlayerAnimationBuilder._pick(_get_animation_player(), [
				_style.jumping_attack_clip(two),
				_style.light_attack_clip(0, two),
			]))
		AttackKind.KICK:
			return _resolve(PlayerAnimationBuilder._pick(_get_animation_player(), [
				_style.kick_clip(two),
				_style.light_attack_clip(0, two),
			]))
		AttackKind.SHIELD:
			return _resolve(PlayerAnimationBuilder._pick(_get_animation_player(), [
				_style.shield_attack_clip(combo_index),
				_style.light_attack_clip(0, two),
			]))

	return &""


func get_attack_length(kind: AttackKind, combo_index: int = 0) -> float:
	return _clip_length(attack_clip(kind, combo_index))


func _resolve(clip: StringName) -> StringName:
	return PlayerAnimationBuilder.resolve(_get_animation_player(), clip)


func _tree_node(root: AnimationNodeBlendTree, node_name: StringName) -> AnimationNode:
	if root == null or not root.has_node(node_name):
		return null
	return root.get_node(node_name)


# ==================================================
# PARRY
# ==================================================

## Fires the parry clip. Returns its length so the caller can scale
## the parry window to the animation.
func play_parry() -> float:
	if _tree == null or _parry_anim == null:
		return 0.0

	var clip := _resolve(PlayerAnimationBuilder._pick_short(
		_get_animation_player(),
		PlayerAnimationBuilder.PARRY_CLIPS
	))
	if clip == &"":
		return 0.0

	_parry_anim.animation = clip
	_tree.set(
		"parameters/ParryShot/request",
		AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE
	)
	return _clip_length(clip)


# ==================================================
# GENERIC ONE-SHOTS
# ==================================================

func play_oneshot(node_name: StringName) -> void:
	if _tree == null:
		return

	# A fresh hit reaction clears the "cancelled" flag so the new clip
	# can root the capsule again.
	if HIT_REACTIONS.has(node_name):
		_hit_reaction_cancelled = false

	_tree.set(
		"parameters/%s/request" % node_name,
		AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE
	)


func fade_out_oneshot(node_name: StringName) -> void:
	if _tree == null:
		return

	_tree.set(
		"parameters/%s/request" % node_name,
		AnimationNodeOneShot.ONE_SHOT_REQUEST_FADE_OUT
	)


func is_oneshot_active(node_name: StringName) -> bool:
	if _tree == null:
		return false

	return bool(_tree.get("parameters/%s/active" % node_name))


# ==================================================
# DEATH
# ==================================================
# Health hitting zero hands the body to the death clip and switches the
# tree off, so nothing blends locomotion back over the corpse. The last
# frame is held until something (a future respawn/ragdoll) takes over.

const DEATH_CLIP := &"UAL1_Standard_DS1_FixedFingers/Death01"


## Plays the one-shot death clip directly on the AnimationPlayer and
## leaves the body on its final pose. Returns the clip length, or 0.0
## when no death clip exists.
func play_death() -> float:
	if _dead:
		return 0.0

	_dead = true
	_resting = false

	if _tree != null:
		_tree.active = false

	var player := _get_animation_player()
	if player == null:
		return 0.0

	var clip := _find_death_clip(player)
	if clip == &"":
		return 0.0

	var anim := player.get_animation(clip)
	if anim != null:
		anim.loop_mode = Animation.LOOP_NONE

	player.play(clip)
	player.seek(0.0, true)
	return _clip_length(clip)


func is_dead() -> bool:
	return _dead


## The player's animation player can expose the same clip under the
## library name, the bare name, or an imported variant. Match the id
## rather than hard-coding one path.
func _find_death_clip(player: AnimationPlayer) -> StringName:
	if player.has_animation(DEATH_CLIP):
		return DEATH_CLIP

	for full_name in player.get_animation_list():
		if String(full_name).ends_with("Death01"):
			return full_name

	return &""


# ==================================================
# WELL REST
# ==================================================
# The bonfire rest clips double as "sitting at the well":
# sit down, hold the seated pose, stand back up. While
# resting, the AnimationTree is switched off and the
# AnimationPlayer plays the clips directly, because the
# tree's locomotion graph has no seated state to blend
# into. Everything is restored on stand-up.

const REST_SIT_CLIP := "a00_7700"
const REST_IDLE_CLIP := "a00_7701"
const REST_STAND_CLIP := "a00_7702"

## True from sit_at_well() until end_well_rest().
var _resting: bool = false


## Starts the sit-down clip. Returns its length in seconds so the
## caller can open the well menu once the character is seated.
## Returns 0.0 when the clips are missing (rest still works, the
## player just stays standing).
func sit_at_well() -> float:
	if _resting:
		return 0.0

	var player := _get_animation_player()
	if player == null:
		return 0.0

	var clip := _rest_clip(REST_SIT_CLIP)
	if not player.has_animation(clip):
		return 0.0

	_resting = true
	if _tree != null:
		_tree.active = false

	player.play(clip)
	player.seek(0.0, true)
	return _clip_length(clip)


## Swaps to the seated idle pose and holds it. Called once the
## sit-down clip has finished and the well menu is about to open.
func hold_rest_pose() -> void:
	if not _resting:
		return

	var player := _get_animation_player()
	if player == null:
		return

	var clip := _rest_clip(REST_IDLE_CLIP)
	if not player.has_animation(clip):
		return

	player.play(clip)
	player.seek(0.0, true)


## Starts the stand-up clip. Returns its length in seconds so the
## caller can hand control back when the pose has finished.
func stand_from_well() -> float:
	if not _resting:
		return 0.0

	var player := _get_animation_player()
	if player == null:
		_resting = false
		return 0.0

	var clip := _rest_clip(REST_STAND_CLIP)
	if not player.has_animation(clip):
		end_well_rest()
		return 0.0

	player.play(clip)
	player.seek(0.0, true)
	return _clip_length(clip)


## Ends the rest: the AnimationTree takes the body back.
func end_well_rest() -> void:
	if not _resting:
		return

	_resting = false

	var player := _get_animation_player()
	if player != null:
		player.stop()

	if _tree != null:
		_tree.active = true
	_reapply_state()


func is_resting() -> bool:
	return _resting


## Full AnimationPlayer name for one of the shared a00 rest clips.
func _rest_clip(clip_id: String) -> StringName:
	return StringName("%s/%s%s" % [
		WeaponAnimationStyle.CLIP_LIBRARY,
		WeaponAnimationStyle.CLIP_FOLDER,
		clip_id,
	])


# ==================================================
# CLIP LOOKUP
# ==================================================

## Length of the clip whose id (e.g. "a00_0700") matches, or fallback.
## Dodge timing is read from the real clip so the capsule stops when
## the pose does, not on a guessed timer.
func get_clip_length(clip_id: String, fallback: float) -> float:
	var player := _get_animation_player()
	if player == null:
		return fallback

	for full_name in player.get_animation_list():
		var parts := String(full_name).get_file().split("|")
		if parts[parts.size() - 1] == clip_id:
			return player.get_animation(full_name).length

	push_warning("PlayerAnimator: clip '%s' not found, using fallback %.2fs" % [clip_id, fallback])
	return fallback


func _clip_length(clip: StringName) -> float:
	var player := _get_animation_player()
	if player == null or clip == &"" or not player.has_animation(clip):
		return 0.0
	return player.get_animation(clip).length


func _get_animation_player() -> AnimationPlayer:
	if _tree != null:
		var path: NodePath = _tree.anim_player
		if not path.is_empty():
			var found := _tree.get_node_or_null(path) as AnimationPlayer
			if found != null:
				return found

	return get_node_or_null(
		"../Model/UAL1_Standard/AnimationPlayer"
	) as AnimationPlayer
