extends RefCounted
class_name YBotAnimHelper


static func inspect_ual2() -> void:
	var ual2_scene := load("res://Scenes/Player/animation/UAL2_Standard.glb") as PackedScene
	var ual2 := ual2_scene.instantiate()
	var ual2_player := ual2.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ual2_player == null:
		print("NO UAL2 ANIMATIONPLAYER")
		ual2.free()
		return
	print("UAL2 animations: ", ual2_player.get_animation_list())
	for anim_name in ["Sword_Block", "Sword_Regular_A", "Shield_OneShot", "Idle_Shield_Loop"]:
		if ual2_player.has_animation(anim_name):
			var anim := ual2_player.get_animation(anim_name)
			print("--- ", anim_name, " length=", anim.length, " tracks=", anim.get_track_count())
			for i in range(mini(6, anim.get_track_count())):
				print("    ", anim.track_get_path(i))
	ual2.free()


static func merge_ual2() -> void:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		push_error("YBotAnimHelper: no edited scene open")
		return
	var anim_player := root.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if anim_player == null:
		push_error("YBotAnimHelper: AnimationPlayer not found on edited scene")
		return

	var ual2_scene := load("res://Scenes/Player/animation/UAL2_Standard.glb") as PackedScene
	var ual2 := ual2_scene.instantiate()
	var ual2_player := ual2.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ual2_player == null:
		push_error("YBotAnimHelper: no AnimationPlayer inside UAL2 scene")
		ual2.free()
		return

	var lib := AnimationLibrary.new()
	for anim_name in ual2_player.get_animation_list():
		var anim := ual2_player.get_animation(anim_name).duplicate(true) as Animation
		_remap_tracks(anim)
		lib.add_animation(anim_name, anim)
	ual2.free()

	var lib_path := "res://Scenes/Player/animation/UAL2_Animations.tres"
	var err := ResourceSaver.save(lib, lib_path)
	if err != OK:
		push_error("YBotAnimHelper: failed to save library, error " + str(err))
		return

	if anim_player.has_animation_library("UAL2"):
		anim_player.remove_animation_library("UAL2")

	var loaded_lib := load(lib_path) as AnimationLibrary
	anim_player.add_animation_library("UAL2", loaded_lib)
	EditorInterface.save_scene()
	print("YBotAnimHelper: merged UAL2 library (", loaded_lib.get_animation_list().size(), " animations)")


static func _remap_tracks(anim: Animation) -> void:
	for i in range(anim.get_track_count()):
		var path := anim.track_get_path(i)
		var path_text := str(path)
		path_text = path_text.replace("%Skeleton3D:", "%GeneralSkeleton:")
		path_text = path_text.replace("Armature/Skeleton3D:", "Armature/GeneralSkeleton:")
		path_text = path_text.replace(":Skeleton3D:", ":GeneralSkeleton:")
		anim.track_set_path(i, NodePath(path_text))
