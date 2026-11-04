@tool
extends EditorScript


func _run() -> void:
	var ual2_scene: PackedScene = load("res://Scenes/Player/animation/UAL2_Standard.glb")
	var ual2 := ual2_scene.instantiate()
	var ual2_player := ual2.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ual2_player == null:
		print("NO UAL2 ANIMATIONPLAYER")
		ual2.free()
		return
	print("UAL2 animations: ", ual2_player.get_animation_list())
	for anim_name in ["Sword_Block", "Sword_Regular_A", "Shield_OneShot", "Idle_Shield_Loop"]:
		if ual2_player.has_animation(anim_name):
			var anim: Animation = ual2_player.get_animation(anim_name)
			print("--- ", anim_name, " length=", anim.length, " tracks=", anim.get_track_count())
			var limit := mini(6, anim.get_track_count())
			for i in range(limit):
				print("    ", anim.track_get_path(i))
	ual2.free()
