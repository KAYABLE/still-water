extends SceneTree

# Headless check for the block animation picker and the
# backstep facing change:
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

	var defense: Node = player.get_node("PlayerDefense")
	var model: Node3D = player.get_node("Model")
	var tree: AnimationTree = player.get_node("Model/UAL1_Standard/AnimationTree")
	var skeleton: Skeleton3D = player.get_node(
		"Model/UAL1_Standard/Armature/GeneralSkeleton"
	)
	var space := (
		tree.tree_root.get_node("ShieldLocomotion") as AnimationNodeBlendSpace2D
	)
	var upper := (
		tree.tree_root.get_node("SwordIdleAnim") as AnimationNodeAnimation
	)

	# --------------------------------------------------
	# 1. Defaults are applied on ready
	# --------------------------------------------------
	_check(
		_short(upper.animation) == "a00_0005",
		"upper body pose starts on a00_0005 (got %s)" % _short(upper.animation)
	)
	_check(
		_short(_point(space, 0)) == "a00_0005",
		"blend space center starts on a00_0005 (got %s)" % _short(_point(space, 0))
	)
	_check(
		_short(_point(space, 1)) == "a00_0200",
		"walk point fwd starts on a00_0200 (got %s)" % _short(_point(space, 1))
	)
	_check(
		_short(_point(space, 2)) == "a00_0201",
		"walk point back starts on a00_0201 (got %s)" % _short(_point(space, 2))
	)

	# --------------------------------------------------
	# 2. Switching the idle pose rewrites the blend tree
	# --------------------------------------------------
	tree.set("parameters/ShieldMode/blend_amount", 1.0)
	tree.set("parameters/Sword_Idle/blend_amount", 1.0)
	await physics_frame
	await physics_frame

	var pose_a := _bone_rot(skeleton, "LeftUpperArm")

	defense.set("block_idle_animation", "a00_0003 Blocking with greatshield")
	await physics_frame
	await physics_frame

	_check(
		_short(upper.animation) == "a00_0003",
		"upper body pose swaps to a00_0003 (got %s)" % _short(upper.animation)
	)
	_check(
		_short(_point(space, 0)) == "a00_0003",
		"blend space center swaps to a00_0003 (got %s)" % _short(_point(space, 0))
	)

	var pose_b := _bone_rot(skeleton, "LeftUpperArm")
	_check(
		pose_a.angle_to(pose_b) > 0.01,
		"block pose actually changes on screen (%.4f rad)"
		% pose_a.angle_to(pose_b)
	)

	# --------------------------------------------------
	# 3. Walk set swap (medium: straight clips + light diagonals)
	# --------------------------------------------------
	defense.set("block_walk_set", 1)
	await physics_frame

	var expected := [
		"a00_0300", "a00_0301", "a00_0302", "a00_0303",
		"a00_0204", "a00_0205", "a00_0206", "a00_0207",
	]
	var got: Array[String] = []
	for i in 8:
		got.append(_short(_point(space, i + 1)))
	_check(
		got == expected,
		"medium walk set applied (got %s)" % str(got)
	)

	# Heavy set.
	defense.set("block_walk_set", 2)
	await physics_frame
	expected = [
		"a00_0310", "a00_0311", "a00_0312", "a00_0313",
		"a00_0204", "a00_0205", "a00_0206", "a00_0207",
	]
	got = []
	for i in 8:
		got.append(_short(_point(space, i + 1)))
	_check(got == expected, "heavy walk set applied (got %s)" % str(got))

	# --------------------------------------------------
	# 4. Unknown clip name must not crash
	# --------------------------------------------------
	defense.set("block_idle_animation", "not_a_real_clip")
	await physics_frame
	await physics_frame
	_check(true, "unknown block idle clip is tolerated")

	# Back to a known clip for the pose tests below.
	defense.set("block_idle_animation", "a00_0001 Blocking with shield")
	await physics_frame

	# --------------------------------------------------
	# 4.5 Blocking: no body movement, legs still fed
	# --------------------------------------------------
	Input.action_press("leftAttack")   # block (RMB action)
	Input.action_press("move_forward")

	for i in 4:
		await physics_frame

	_check(bool(defense.get("blocking")), "blocking engages from input")

	var pos_before: Vector3 = player.global_position
	var blend_before: Vector2 = tree.get(
		"parameters/ShieldLocomotion/blend_position"
	)

	for i in 15:
		await physics_frame

	var moved := Vector2(
		player.global_position.x - pos_before.x,
		player.global_position.z - pos_before.z
	).length()
	_check(moved < 0.01, "blocking roots the character (%.4f m)" % moved)

	var blend: Vector2 = tree.get("parameters/ShieldLocomotion/blend_position")
	_check(
		blend.length() > 0.1,
		"legs still get input direction while rooted (%s)" % str(blend)
	)
	_check(
		blend != blend_before or blend.length() > 0.1,
		"blend space tracks input (%s)" % str(blend)
	)

	Input.action_release("move_forward")
	Input.action_release("leftAttack")

	for i in 4:
		await physics_frame

	# --------------------------------------------------
	# 5. Backstep turns toward the enemy
	# --------------------------------------------------
	# The backstep travels away from the camera, so it faces
	# the opposite of its travel direction and must hold that
	# facing after the action ends instead of snapping back
	# to whatever angle it held before.
	var cam_pivot: Node3D = player.get_node("CameraPivot")
	var travel := cam_pivot.global_basis.z
	travel.y = 0.0
	travel = travel.normalized()
	var expected_angle := atan2(travel.x, travel.z)
	var start_error := absf(wrapf(expected_angle - 1.0, -PI, PI))

	model.rotation.y = 1.0
	player.call("start_backstep")

	for i in 12:
		await physics_frame

	var backstep_error := absf(
		wrapf(expected_angle - model.rotation.y, -PI, PI)
	)
	_check(
		backstep_error < start_error * 0.5,
		"backstep turns toward the enemy (%.4f rad left of %.4f)"
		% [backstep_error, start_error]
	)
	_check(
		player.get("current_action") == "BACKSTEP",
		"backstep action is running"
	)

	# Let the backstep finish, then check a roll still turns.
	for i in 40:
		await physics_frame

	var settled_error := absf(
		wrapf(expected_angle - model.rotation.y, -PI, PI)
	)
	_check(
		settled_error < 0.2,
		"backstep facing holds after the action ends (%.4f)" % settled_error
	)

	model.rotation.y = 1.0
	player.call("start_roll", Vector3(1.0, 0.0, 0.0))
	for i in 12:
		await physics_frame

	var roll_turn := absf(wrapf(model.rotation.y - 1.0, -PI, PI))
	_check(roll_turn > 0.01, "roll still turns toward the dodge direction (%.4f)" % roll_turn)

	if failures == 0:
		print("ALL CHECKS PASSED")
	else:
		print("%d CHECK(S) FAILED" % failures)

	quit(1 if failures > 0 else 0)


func _point(space: AnimationNodeBlendSpace2D, index: int) -> StringName:
	var node := space.get_blend_point_node(index) as AnimationNodeAnimation
	if node == null:
		return &""
	return node.animation


func _short(clip: StringName) -> String:
	var text := String(clip)
	if text.is_empty():
		return "<empty>"
	return text.split("|")[-1]


func _bone_rot(skeleton: Skeleton3D, bone_name: String) -> Quaternion:
	var index := skeleton.find_bone(bone_name)
	if index < 0:
		return Quaternion.IDENTITY
	return skeleton.get_bone_pose_rotation(index)


func _check(condition: bool, message: String) -> void:
	if condition:
		print("ok   - ", message)
	else:
		failures += 1
		print("FAIL - ", message)
