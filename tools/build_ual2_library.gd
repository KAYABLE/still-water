extends SceneTree


func _init() -> void:
	var ual2_scene: PackedScene = load("res://Scenes/Player/animation/UAL2_Standard.glb")
	var ual2 := ual2_scene.instantiate()
	var ual2_player := ual2.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ual2_player == null:
		print("NO UAL2 ANIMATIONPLAYER")
		quit(1)
		return

	for anim_name in ["Sword_Block", "Sword_Regular_A", "Shield_OneShot", "Idle_Shield_Loop", "Sword_Regular_Combo"]:
		if ual2_player.has_animation(anim_name):
			var sample: Animation = ual2_player.get_animation(anim_name)
			print("--- ", anim_name, " length=", sample.length, " tracks=", sample.get_track_count())
			for i in range(mini(4, sample.get_track_count())):
				print("    ", sample.track_get_path(i))

	var lib := AnimationLibrary.new()
	for anim_name in ual2_player.get_animation_list():
		var anim: Animation = ual2_player.get_animation(anim_name).duplicate(true)
		_remap(anim)
		lib.add_animation(anim_name, anim)

	var err := ResourceSaver.save(lib, "res://Scenes/Player/animation/UAL2_Animations.tres")
	print("SAVE RESULT: ", err)
	ual2.free()
	quit()


func _remap(anim: Animation) -> void:
	for i in range(anim.get_track_count()):
		var p := str(anim.track_get_path(i))
		p = p.replace("%Skeleton3D:", "%GeneralSkeleton:")
		p = p.replace("Armature/Skeleton3D:", "Armature/GeneralSkeleton:")
		anim.track_set_path(i, NodePath(p))
