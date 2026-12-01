extends SceneTree

# Headless check for the DS1 animation system:
#   - the tree is generated from the equipped weapon style
#   - straight sword / axe clips resolve to their own banks
#   - one-handed vs two-handed attacks use 3000 / 4000 offsets
#   - light and heavy combos step through the DS1 combo clips
#   - shield block poses (normal, greatshield, two-handed) swap
#   - parry uses the Better Parry bank
#
#   godot --headless --path . --script res://tools/test_block_anim.gd

var failures: int = 0


func _init() -> void:
	_run()


func _run() -> void:
	var scene := load("res://Scenes/Player/player.tscn") as PackedScene
	if scene == null:
		print("FAIL could not load Scenes/Player/player.tscn")
		quit(1)
		return

	var player := scene.instantiate()
	root.add_child(player)

	await process_frame
	await process_frame

	var animator: PlayerAnimator = player.get_node("Animator")
	var defense: Node = player.get_node("PlayerDefense")

	# The defense node pushes the *equipped* shield's block style every
	# frame; pause it so the block-pose checks below can drive the
	# animator directly. It is re-enabled for the input check at the end.
	defense.set_process(false)
	var tree: AnimationTree = player.get_node("Model/UAL1_Standard/AnimationTree")

	if animator == null or tree == null or tree.tree_root == null:
		print("FAIL animator did not build the tree")
		quit(1)
		return

	var root_tree := tree.tree_root as AnimationNodeBlendTree

	# --------------------------------------------------
	# 1. Straight sword style builds the sword clips
	# --------------------------------------------------
	var locomotion := root_tree.get_node("Locomotion") as AnimationNodeBlendSpace1D
	var strafe := root_tree.get_node("StrafeLocomotion") as AnimationNodeBlendSpace2D
	var shield_space := root_tree.get_node("ShieldLocomotion") as AnimationNodeBlendSpace2D
	var upper := root_tree.get_node("SwordIdleAnim") as AnimationNodeAnimation

	_check(_short(_point1(locomotion, 0)) == "a00_0000", "idle is a00_0000 (got %s)" % _short(_point1(locomotion, 0)))
	_check(_short(_point1(locomotion, 1)) == "a00_0500", "jog is a00_0500 (got %s)" % _short(_point1(locomotion, 1)))
	_check(_short(_point1(locomotion, 2)) == "a00_0510", "run is a00_0510 (got %s)" % _short(_point1(locomotion, 2)))
	_check(_short(_point2(strafe, 1)) == "a00_0200", "locked-on forward walk is a00_0200 (got %s)" % _short(_point2(strafe, 1)))
	_check(_short(_point2(strafe, 5)) == "a00_0204", "locked-on forward-left walk is a00_0204 (got %s)" % _short(_point2(strafe, 5)))

	# --------------------------------------------------
	# 2. Attacks use the straight-sword attack bank
	# --------------------------------------------------
	_check(_short(animator.attack_clip(PlayerAnimator.AttackKind.LIGHT, 0)) == "a23_3000", "1H light A is a23_3000")
	_check(_short(animator.attack_clip(PlayerAnimator.AttackKind.LIGHT, 1)) == "a23_3001", "1H light B is a23_3001")
	_check(_short(animator.attack_clip(PlayerAnimator.AttackKind.LIGHT, 2)) == "a23_3002", "1H light repeat is a23_3002")
	_check(_short(animator.attack_clip(PlayerAnimator.AttackKind.HEAVY, 0)) == "a23_3300", "1H strong A is a23_3300")
	_check(_short(animator.attack_clip(PlayerAnimator.AttackKind.RUNNING)) == "a23_3500", "1H running attack is a23_3500")
	_check(_short(animator.attack_clip(PlayerAnimator.AttackKind.ROLLING)) == "a23_3900", "1H rolling attack is a23_3900")

	# --------------------------------------------------
	# 3. Two-handed swaps to the 4000 offsets
	# --------------------------------------------------
	animator.set_two_handed(true)
	await physics_frame
	_check(_short(animator.attack_clip(PlayerAnimator.AttackKind.LIGHT, 0)) == "a23_4000", "2H light A is a23_4000")
	_check(_short(animator.attack_clip(PlayerAnimator.AttackKind.HEAVY, 0)) == "a23_4300", "2H strong A is a23_4300")
	var th_locomotion := (tree.tree_root as AnimationNodeBlendTree).get_node("Locomotion") as AnimationNodeBlendSpace1D
	_check(_short(_point1(th_locomotion, 0)) == "a10_0000", "2H idle uses the two-handed stance a10_0000 (got %s)" % _short(_point1(th_locomotion, 0)))
	animator.set_two_handed(false)
	await physics_frame

	# --------------------------------------------------
	# 4. Equipping an axe rebuilds on the axe bank
	# --------------------------------------------------
	animator.apply_weapon_style(WeaponAnimationStyle.for_category(30))
	await physics_frame
	_check(_short(animator.attack_clip(PlayerAnimator.AttackKind.LIGHT, 0)) == "a30_3000", "axe light A is a30_3000")
	_check(_short(animator.attack_clip(PlayerAnimator.AttackKind.HEAVY, 0)) == "a30_3300", "axe strong A is a30_3300")
	var axe_locomotion := (tree.tree_root as AnimationNodeBlendTree).get_node("Locomotion") as AnimationNodeBlendSpace1D
	_check(_short(_point1(axe_locomotion, 0)) == "a02_0000", "axe idle uses the one-handed-heavy stance a02_0000 (got %s)" % _short(_point1(axe_locomotion, 0)))

	# Back to the sword for the block checks; refetch the nodes because
	# a style change replaces the whole tree root.
	animator.apply_weapon_style(WeaponAnimationStyle.for_category(23))
	await physics_frame
	root_tree = tree.tree_root as AnimationNodeBlendTree
	upper = root_tree.get_node("SwordIdleAnim") as AnimationNodeAnimation
	shield_space = root_tree.get_node("ShieldLocomotion") as AnimationNodeBlendSpace2D

	# --------------------------------------------------
	# 5. Block poses: shield, greatshield, two-handed shield
	# --------------------------------------------------
	animator.set_shield_state(false, true, false)
	await physics_frame
	_check(_short(upper.animation) == "a00_0001", "normal shield block pose is a00_0001 (got %s)" % _short(upper.animation))
	_check(_short(_point2(shield_space, 0)) == "a00_0001", "block blend center is a00_0001")
	_check(_short(_point2(shield_space, 1)) == "a00_0200", "block forward walk is a00_0200")
	_check(_short(_point2(shield_space, 5)) == "a00_0204", "block forward-left falls back to a00_0204")

	animator.set_shield_state(true, true, false)
	await physics_frame
	root_tree = tree.tree_root as AnimationNodeBlendTree
	upper = root_tree.get_node("SwordIdleAnim") as AnimationNodeAnimation
	shield_space = root_tree.get_node("ShieldLocomotion") as AnimationNodeBlendSpace2D
	_check(_short(upper.animation) == "a00_0003", "greatshield block pose is a00_0003 (got %s)" % _short(upper.animation))

	animator.set_shield_state(false, true, true)
	await physics_frame
	root_tree = tree.tree_root as AnimationNodeBlendTree
	upper = root_tree.get_node("SwordIdleAnim") as AnimationNodeAnimation
	shield_space = root_tree.get_node("ShieldLocomotion") as AnimationNodeBlendSpace2D
	_check(_short(upper.animation) == "a15_0001", "right-hand/two-handed shield pose is a15_0001 (got %s)" % _short(upper.animation))
	_check(_short(_point2(shield_space, 1)) == "a15_0200", "two-handed shield forward walk is a15_0200 (got %s)" % _short(_point2(shield_space, 1)))
	animator.set_shield_state(false, true, false)
	await physics_frame

	# --------------------------------------------------
	# 6. Parry uses the Better Parry bank
	# --------------------------------------------------
	_check(animator.can_parry(), "parry enabled for a parry shield")
	var parry_anim := (tree.tree_root as AnimationNodeBlendTree).get_node("ParryAnim") as AnimationNodeAnimation
	_check(_short(parry_anim.animation) == "a91_5100", "parry clip is a91_5100 (got %s)" % _short(parry_anim.animation))
	_check(animator.play_parry() > 0.0, "parry reports a real clip length")
	await physics_frame
	_check(animator.is_parrying(), "parry one-shot is active")

	# --------------------------------------------------
	# 7. Blocking still feeds the 8-way legs
	# --------------------------------------------------
	defense.set_process(true)
	await physics_frame
	Input.action_press("leftAttack")
	Input.action_press("move_forward")
	for i in 12:
		await physics_frame

	_check(bool(defense.get("blocking")), "blocking engages from input")
	var blend: Vector2 = tree.get("parameters/ShieldLocomotion/blend_position")
	print("     debug: velocity=%s blend=%s" % [player.get("velocity"), blend])
	_check(blend.length() > 0.1, "legs still get input direction while blocking (%s)" % str(blend))

	Input.action_release("move_forward")
	Input.action_release("leftAttack")
	for i in 4:
		await physics_frame

	if failures == 0:
		print("ALL CHECKS PASSED")
	else:
		print("%d CHECK(S) FAILED" % failures)

	quit(1 if failures > 0 else 0)


func _point1(space: AnimationNodeBlendSpace1D, index: int) -> StringName:
	var node := space.get_blend_point_node(index) as AnimationNodeAnimation
	return node.animation if node != null else &""


func _point2(space: AnimationNodeBlendSpace2D, index: int) -> StringName:
	var node := space.get_blend_point_node(index) as AnimationNodeAnimation
	return node.animation if node != null else &""


func _short(clip: StringName) -> String:
	var text := String(clip)
	if text.is_empty():
		return "<empty>"
	return text.split("|")[-1]


func _check(condition: bool, message: String) -> void:
	if condition:
		print("ok   - ", message)
	else:
		failures += 1
		print("FAIL - ", message)
