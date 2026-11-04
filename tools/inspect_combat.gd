extends SceneTree


const SOURCES := [
	"res://Scenes/Player/animation/Combat/1H/HumanM@Attack1H01_R.fbx",
	"res://Scenes/Player/animation/Combat/2H/HumanM@Attack2H01.fbx",
	"res://Scenes/Player/animation/Combat/Shield/HumanM@AttackShield01.fbx",
	"res://Scenes/Player/animation/Combat/1H/HumanM@CombatIdle1H01.fbx",
]


func _init() -> void:
	for path in SOURCES:
		var packed := load(path) as PackedScene
		if packed == null:
			print("MISSING: ", path)
			continue

		var root := packed.instantiate()
		var player := root.find_child("AnimationPlayer", true, false) as AnimationPlayer
		print("=== ", path)
		if player == null:
			print("  no AnimationPlayer")
			root.free()
			continue

		for anim_name in player.get_animation_list():
			var anim := player.get_animation(anim_name)
			print("  anim ", anim_name, " len=", anim.length, " tracks=", anim.get_track_count())
			for i in range(mini(3, anim.get_track_count())):
				print("    ", anim.track_get_path(i))
		root.free()

	quit()
