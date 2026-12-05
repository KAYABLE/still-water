class_name PlayerAnimationBuilder
extends RefCounted

# ==================================================
# PLAYER ANIMATION TREE BUILDER
#
# Generates the player's AnimationNodeBlendTree from a
# WeaponAnimationStyle. One authored tree per weapon
# would duplicate the same graph for every weapon class;
# instead the graph shape is fixed here and only the
# clips it points at come from the style resource.
#
# Graph, back to front:
#
#   Locomotion (idle/jog/run)        blended by real speed
#     -> ShieldMode                  block locomotion set
#     -> LockOnMode                  locked-on 8-way set
#     -> RollShot / BackstepShot     dodge clips
#     -> Sword_Idle                  upper-body shield pose
#     -> AttackShot                  current attack clip
#     -> ParryShot
#     -> SwapShot
#     -> HitReact*                   damage reactions
#     -> output
#
# Every node name is stable because the animator and the
# equipment controller address them through parameters.
# ==================================================

# Upper body only: lets the block pose sit on top of walking legs
# while the character moves with the shield up.
const UPPER_BODY_FILTERS := [
	"%GeneralSkeleton:Chest",
	"%GeneralSkeleton:Head",
	"%GeneralSkeleton:LeftHand",
	"%GeneralSkeleton:LeftIndexDistal",
	"%GeneralSkeleton:LeftIndexIntermediate",
	"%GeneralSkeleton:LeftIndexProximal",
	"%GeneralSkeleton:LeftLittleDistal",
	"%GeneralSkeleton:LeftLittleIntermediate",
	"%GeneralSkeleton:LeftLittleProximal",
	"%GeneralSkeleton:LeftLowerArm",
	"%GeneralSkeleton:LeftMiddleDistal",
	"%GeneralSkeleton:LeftMiddleIntermediate",
	"%GeneralSkeleton:LeftMiddleProximal",
	"%GeneralSkeleton:LeftRingDistal",
	"%GeneralSkeleton:LeftRingIntermediate",
	"%GeneralSkeleton:LeftRingProximal",
	"%GeneralSkeleton:LeftShoulder",
	"%GeneralSkeleton:LeftThumbDistal",
	"%GeneralSkeleton:LeftThumbMetacarpal",
	"%GeneralSkeleton:LeftThumbProximal",
	"%GeneralSkeleton:LeftUpperArm",
	"%GeneralSkeleton:Neck",
	"%GeneralSkeleton:RightHand",
	"%GeneralSkeleton:RightIndexDistal",
	"%GeneralSkeleton:RightIndexIntermediate",
	"%GeneralSkeleton:RightIndexProximal",
	"%GeneralSkeleton:RightLittleDistal",
	"%GeneralSkeleton:RightLittleIntermediate",
	"%GeneralSkeleton:RightLittleProximal",
	"%GeneralSkeleton:RightLowerArm",
	"%GeneralSkeleton:RightMiddleDistal",
	"%GeneralSkeleton:RightMiddleIntermediate",
	"%GeneralSkeleton:RightMiddleProximal",
	"%GeneralSkeleton:RightRingDistal",
	"%GeneralSkeleton:RightRingIntermediate",
	"%GeneralSkeleton:RightRingProximal",
	"%GeneralSkeleton:RightShoulder",
	"%GeneralSkeleton:RightThumbDistal",
	"%GeneralSkeleton:RightThumbMetacarpal",
	"%GeneralSkeleton:RightThumbProximal",
	"%GeneralSkeleton:RightUpperArm",
	"%GeneralSkeleton:Spine",
	"%GeneralSkeleton:UpperChest",
]

# Shared, weapon-independent clips from the base a00 bank.
const ROLL_CLIP := "a00_0700"
const BACKSTEP_CLIP := "a00_0680"
const SWAP_CLIP := "a00_0066"
const HIT_BLOCK_CLIP := "a00_0146"
const HIT_FRONT_CLIP := "a00_2003"
const HIT_BACK_CLIP := "a00_2004"
const HIT_LEFT_CLIP := "a00_2005"
const HIT_RIGHT_CLIP := "a00_2006"
const HIT_GUARD_BREAK_CLIP := "a00_2007"
const PARRY_CLIPS := ["a91_5100", "a91_5102", "a91_5103"]

# Blend space layout: +y forward, +x right. Index 0 is idle, then
# the eight walk directions in DS1 clip order (200..207).
const WALK_POINTS := [
	Vector2(0.0, 0.0),
	Vector2(0.0, 1.0),
	Vector2(0.0, -1.0),
	Vector2(-1.0, 0.0),
	Vector2(1.0, 0.0),
	Vector2(-0.7071, 0.7071),
	Vector2(0.7071, 0.7071),
	Vector2(-0.7071, -0.7071),
	Vector2(0.7071, -0.7071),
]
const WALK_POINT_NAMES := [
	"Idle", "Fwd", "Back", "Left", "Right", "FwdLeft", "FwdRight", "BackLeft", "BackRight",
]


## Builds the whole tree for `style` against the clips that actually
## exist in `anim_player`. Missing variants fall back down the DS1
## hierarchy (two-handed -> one-handed, heavy -> quick) instead of
## pointing at a clip the player doesn't have.
static func build(
	style: WeaponAnimationStyle,
	anim_player: AnimationPlayer,
	greatshield_block: bool,
	two_handed: bool,
	two_handed_shield: bool
) -> AnimationNodeBlendTree:
	var tree := AnimationNodeBlendTree.new()
	if style == null or anim_player == null:
		return tree

	# ---------- Locomotion ----------
	var locomotion := AnimationNodeBlendSpace1D.new()
	locomotion.min_space = 0.0
	locomotion.max_space = 10.0
	_add_point(locomotion, _anim_loop(anim_player, style.idle_clip(two_handed)), 0.0, "Idle")
	_add_point(locomotion, _anim_loop(anim_player, style.jog_clip(two_handed)), 5.0, "Jog")
	_add_point(locomotion, _anim_loop(anim_player, style.run_clip(two_handed)), 8.0, "Run")
	tree.add_node(&"Locomotion", locomotion, Vector2(-660, 180))

	# ---------- Locked-on 8-way locomotion ----------
	# DS1 only authors one jog clip (forward), so the forward point uses
	# it and the other directions keep their directional walk clips.
	# PlayerAnimator time-scales each point to the lock-on pace.
	var strafe := AnimationNodeBlendSpace2D.new()
	strafe.min_space = Vector2(-1, -1)
	strafe.max_space = Vector2(1, 1)
	for i in WALK_POINTS.size():
		var clip: StringName
		if i == 0:
			clip = style.idle_clip(two_handed)
		elif i == 1:
			clip = _pick(anim_player, [
				style.jog_clip(two_handed),
				style.walk_clip(0, two_handed),
				_fallback_walk(0),
			])
		else:
			clip = _pick(anim_player, [
				style.walk_clip(i - 1, two_handed),
				_fallback_walk(i - 1),
			])
		_add_point_2d(strafe, _anim_loop(anim_player, clip), WALK_POINTS[i], WALK_POINT_NAMES[i])
	tree.add_node(&"StrafeLocomotion", strafe, Vector2(-980, 360))

	# ---------- Shield locomotion ----------
	var shield_space := AnimationNodeBlendSpace2D.new()
	shield_space.min_space = Vector2(-1, -1)
	shield_space.max_space = Vector2(1, 1)
	for i in WALK_POINTS.size():
		var clip: StringName
		if i == 0:
			clip = style.block_idle_clip(greatshield_block, two_handed_shield)
		else:
			clip = _pick(anim_player, [
				style.block_walk_clip(i - 1, two_handed_shield),
				_fallback_walk(i - 1),
			])
		_add_point_2d(shield_space, _anim_loop(anim_player, clip), WALK_POINTS[i], WALK_POINT_NAMES[i])
	tree.add_node(&"ShieldLocomotion", shield_space, Vector2(-600, 600))

	var shield_mode := AnimationNodeBlend2.new()
	tree.add_node(&"ShieldMode", shield_mode, Vector2(-340, 160))
	tree.connect_node(&"ShieldMode", 0, &"Locomotion")
	tree.connect_node(&"ShieldMode", 1, &"ShieldLocomotion")

	var lock_on_mode := AnimationNodeBlend2.new()
	tree.add_node(&"LockOnMode", lock_on_mode, Vector2(-500, 180))
	tree.connect_node(&"LockOnMode", 0, &"ShieldMode")
	tree.connect_node(&"LockOnMode", 1, &"StrafeLocomotion")

	# ---------- Dodges ----------
	tree.add_node(&"Roll", _anim(anim_player, _pick(anim_player, [_short(ROLL_CLIP)])), Vector2(-740, 860))
	tree.add_node(&"Backstep", _anim(anim_player, _pick(anim_player, [_short(BACKSTEP_CLIP)])), Vector2(-740, 1040))

	var roll_shot := AnimationNodeOneShot.new()
	# The fade starts this many seconds before the clip ends, so the body is
	# already back on locomotion when the capsule regains movement control.
	roll_shot.fadeout_time = 0.18
	tree.add_node(&"RollShot", roll_shot, Vector2(-80, 140))
	tree.connect_node(&"RollShot", 0, &"LockOnMode")
	tree.connect_node(&"RollShot", 1, &"Roll")

	var backstep_shot := AnimationNodeOneShot.new()
	backstep_shot.fadeout_time = 0.18
	tree.add_node(&"BackstepShot", backstep_shot, Vector2(240, 140))
	tree.connect_node(&"BackstepShot", 0, &"RollShot")
	tree.connect_node(&"BackstepShot", 1, &"Backstep")

	# ---------- Upper-body block pose ----------
	var sword_idle_anim := _anim_loop(
	anim_player,
	style.block_idle_clip(greatshield_block, two_handed_shield)
)
	tree.add_node(&"SwordIdleAnim", sword_idle_anim, Vector2(-40, 700))

	var sword_idle := AnimationNodeBlend2.new()
	sword_idle.filter_enabled = true
	sword_idle.filters = PackedStringArray(UPPER_BODY_FILTERS)
	tree.add_node(&"Sword_Idle", sword_idle, Vector2(580, 140))
	tree.connect_node(&"Sword_Idle", 0, &"BackstepShot")
	tree.connect_node(&"Sword_Idle", 1, &"SwordIdleAnim")

	# ---------- Attacks (one node, clip swapped per attack) ----------
	var attack_anim := _anim(anim_player, style.light_attack_clip(0, false))
	tree.add_node(&"AttackAnim", attack_anim, Vector2(-40, 900))

	var attack_shot := AnimationNodeOneShot.new()
	attack_shot.fadein_time = 0.06
	attack_shot.fadeout_time = 0.15
	tree.add_node(&"AttackShot", attack_shot, Vector2(900, 140))
	tree.connect_node(&"AttackShot", 0, &"Sword_Idle")
	tree.connect_node(&"AttackShot", 1, &"AttackAnim")

	# ---------- Parry ----------
	var parry_anim := _anim(anim_player, _pick_short(anim_player, PARRY_CLIPS))
	tree.add_node(&"ParryAnim", parry_anim, Vector2(880, 900))

	var parry_shot := AnimationNodeOneShot.new()
	parry_shot.fadein_time = 0.03
	parry_shot.fadeout_time = 0.1
	tree.add_node(&"ParryShot", parry_shot, Vector2(2120, 160))
	tree.connect_node(&"ParryShot", 0, &"AttackShot")
	tree.connect_node(&"ParryShot", 1, &"ParryAnim")

	# ---------- Weapon swap ----------
	tree.add_node(&"SwapAnim", _anim(anim_player, _short(SWAP_CLIP)), Vector2(3960, 540))
	var swap_shot := AnimationNodeOneShot.new()
	swap_shot.fadein_time = 0.05
	swap_shot.fadeout_time = 0.1
	tree.add_node(&"SwapShot", swap_shot, Vector2(4600, 200))
	tree.connect_node(&"SwapShot", 0, &"ParryShot")
	tree.connect_node(&"SwapShot", 1, &"SwapAnim")

	# ---------- Hit reactions ----------
	var previous: StringName = &"SwapShot"
	var reactions := [
		[&"HitReactBlock", HIT_BLOCK_CLIP],
		[&"HitReactFront", HIT_FRONT_CLIP],
		[&"HitReactBack", HIT_BACK_CLIP],
		[&"HitReactLeft", HIT_LEFT_CLIP],
		[&"HitReactRight", HIT_RIGHT_CLIP],
		[&"HitReactGuardBreak", HIT_GUARD_BREAK_CLIP],
	]
	for entry in reactions:
		var node_name: StringName = entry[0]
		var clip: StringName = _short(entry[1])

		var anim_node := _anim(anim_player, _pick(anim_player, [clip]))
		tree.add_node(node_name + "Anim", anim_node, Vector2(1820, 540))

		var shot := AnimationNodeOneShot.new()
		shot.fadein_time = 0.05
		# Blend out before the clip ends so the hit pose never lingers
		# while the player is allowed to move again.
		shot.fadeout_time = 0.16
		tree.add_node(node_name, shot, Vector2(2440, 160))
		tree.connect_node(node_name, 0, previous)
		tree.connect_node(node_name, 1, node_name + "Anim")
		previous = node_name

	tree.connect_node(&"output", 0, previous)
	return tree


## Repoints the clips that depend on the block/shield setup without
## rebuilding the graph, so raising a shield never resets locomotion.
static func apply_block_clips(
	tree: AnimationNodeBlendTree,
	style: WeaponAnimationStyle,
	anim_player: AnimationPlayer,
	greatshield_block: bool,
	two_handed_shield: bool
) -> void:
	if tree == null or style == null or anim_player == null:
		return

	var idle_clip := _clip(anim_player, style.block_idle_clip(greatshield_block, two_handed_shield))

	if tree.has_node(&"SwordIdleAnim"):
		var upper := tree.get_node(&"SwordIdleAnim") as AnimationNodeAnimation
		if upper != null:
			upper.animation = idle_clip

	if not tree.has_node(&"ShieldLocomotion"):
		return
	var space := tree.get_node(&"ShieldLocomotion") as AnimationNodeBlendSpace2D
	if space == null:
		return

	for i in space.get_blend_point_count():
		var clip: StringName
		if i == 0:
			clip = idle_clip
		else:
			clip = _pick(anim_player, [
				style.block_walk_clip(i - 1, two_handed_shield),
				_fallback_walk(i - 1),
			])
		var point := space.get_blend_point_node(i) as AnimationNodeAnimation
		if point != null:
			point.animation = clip


# ==================================================
# HELPERS
# ==================================================

## Public wrapper: resolves a clip to one that exists in the player.
static func resolve(anim_player: AnimationPlayer, clip: StringName) -> StringName:
	return _clip(anim_player, clip)


static func _anim(anim_player: AnimationPlayer, clip: StringName) -> AnimationNodeAnimation:
	var node := AnimationNodeAnimation.new()
	node.animation = _clip(anim_player, clip)
	return node


## Locomotion clips must loop: the import only marks the walk/jog/run clips
## as looping, so the idle clips would otherwise play once and freeze on
## their last frame (which reads as an awkward held pose after an action).
static func _anim_loop(anim_player: AnimationPlayer, clip: StringName) -> AnimationNodeAnimation:
	var node := _anim(anim_player, clip)
	node.loop_mode = Animation.LOOP_LINEAR
	return node


## Resolves a full clip name against the AnimationPlayer, falling back
## to whatever similar animation exists so a missing variant (some
## classes lack 2H strong B, bows lack a melee combo) still animates.
static func _clip(anim_player: AnimationPlayer, clip: StringName) -> StringName:
	if anim_player == null:
		return clip
	if anim_player.has_animation(clip):
		return clip

	var short := _bare_id(clip)
	if short.is_empty():
		return clip

	# Same bank, nearest available id.
	var bank_prefix := short.substr(0, short.find("_") + 1)
	var wanted := int(short.get_slice("_", 1))
	var best: StringName = &""
	var best_distance := 1 << 30
	for full_name in anim_player.get_animation_list():
		var candidate := _bare_id(full_name)
		if not candidate.begins_with(bank_prefix):
			continue
		var candidate_id := int(candidate.get_slice("_", 1))
		var distance := absi(candidate_id - wanted)
		if distance < best_distance:
			best_distance = distance
			best = full_name
	if best != &"":
		return best

	# Different bank: base a00 has the shared fallbacks (200..207 etc.).
	var base := _short("a00_" + short.get_slice("_", 1))
	for full_name in anim_player.get_animation_list():
		if _bare_id(full_name) == _bare_id(base):
			return full_name
	return clip


static func _pick(anim_player: AnimationPlayer, clips: Array) -> StringName:
	for clip in clips:
		if anim_player != null and anim_player.has_animation(clip):
			return clip
	if not clips.is_empty():
		return clips[clips.size() - 1]
	return &""


static func _pick_short(anim_player: AnimationPlayer, shorts: Array) -> StringName:
	var candidates: Array[StringName] = []
	for short in shorts:
		candidates.append(_short(short))
	return _pick(anim_player, candidates)


static func _fallback_walk(direction: int) -> StringName:
	return _short("a00_%04d" % (200 + clampi(direction, 0, 7)))


static func _short(clip_id: String) -> StringName:
	return StringName("%s/%s%s" % [
		WeaponAnimationStyle.CLIP_LIBRARY,
		WeaponAnimationStyle.CLIP_FOLDER,
		clip_id,
	])


static func _bare_id(clip: StringName) -> String:
	var full := String(clip)
	var slash := full.rfind("/")
	if slash >= 0:
		full = full.substr(slash + 1)
	return full.get_slice("|", 2).split(" ")[0]


static func _add_point(
	space: AnimationNodeBlendSpace1D,
	node: AnimationNode,
	position: float,
	point_name: String
) -> void:
	space.add_blend_point(node, position, -1, point_name)


static func _add_point_2d(
	space: AnimationNodeBlendSpace2D,
	node: AnimationNode,
	position: Vector2,
	point_name: String
) -> void:
	space.add_blend_point(node, position, -1, point_name)
