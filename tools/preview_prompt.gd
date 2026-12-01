extends SceneTree

# ==================================================
# PROMPT PREVIEW CAPTURE
#
# Runs the real test map in a window (NOT --headless,
# so there is a renderer), walks the player up to the
# test object, and saves screenshots of the prompt in
# each state to a temp folder for eyeballing.
#
#   godot --path <project> --script \
#     res://tools/preview_prompt.gd
#
# States captured:
#   0_prompt_absent.png       out of range
#   1_prompt_available.png    in range, press interaction
#   2_prompt_holding.png      hold bar mid-charge (separate fixture,
#                             since the well itself is a press now)
#   3_prompt_unavailable.png  target disabled
#   4_prompt_gone.png         walked away
#   5_rest_menu.png           pressed E: walked to the well, rested,
#                             full-screen rest menu open
# ==================================================

const MAP := "res://Scenes/Map/test_map.tscn"
const OUT_DIR := "C:/Users/Kavicharan/AppData/Local/Temp/opencode"

## Where the well's stand spot lives; the approach ends here.
const STAND_SPOT := Vector3(1.9, 0.0, -3.0)

var _fail := false


func _initialize() -> void:
	create_timer(60.0).timeout.connect(func():
		if not _fail:
			print("TIMEOUT")
			quit(2))
	_run()


func _frames(count: int) -> void:
	for i in count:
		await physics_frame


func _shot(filename: String) -> void:
	# One idle frame so the HUD has actually drawn this state.
	await process_frame
	await process_frame
	var img := root.get_texture().get_image()
	var path := OUT_DIR.path_join(filename)
	var err := img.save_png(path)
	if err != OK:
		print("FAIL - could not save ", path, " (", err, ")")
		_fail = true
		return
	print("  saved  ", path, "  (", img.get_width(), "x", img.get_height(), ")")


func _run() -> void:
	print("=== PROMPT PREVIEW ===")

	var packed := load(MAP) as PackedScene
	if packed == null:
		print("FAIL - could not load ", MAP)
		quit(1)
		return

	var scene: Node = packed.instantiate()
	root.add_child(scene)
	await _frames(5)

	var player := scene.get_node_or_null("Player") as Node3D
	var interactor := player.get_node_or_null("PlayerInteractor") as PlayerInteractor
	if player == null or interactor == null:
		print("FAIL - player/interactor missing")
		quit(1)
		return

	# Out of range first, so shot 1 is a clean "appears on approach".
	player.global_position = Vector3(-15, 1.0, -15)
	await _frames(10)

	# A real (unbound) key event through the input pipeline, so
	# PromptManager's device monitor flips AUTOMATIC to the keyboard
	# atlas exactly as it would in play. Out of range, so the press
	# itself does nothing. Calling _unhandled_input directly would
	# skip that monitor and leave the icon stuck on the Xbox default.
	_send(KEY_SHIFT, true)
	await _frames(4)
	_send(KEY_SHIFT, false)
	await _frames(4)
	print("  PromptManager.icons = ", _icon_name())
	await _shot("0_prompt_absent.png")

	# ---- available (the well is a press) -------------
	player.global_position = Vector3(3, 1.0, -3)
	await _frames(15)
	print("  target = ", interactor.current)
	await _shot("1_prompt_available.png")

	# ---- holding (separate fixture) ------------------
	# The well no longer holds, so the bar is captured on a code-built
	# hold zone placed well away from it. The player stands inside
	# that zone; the well drops out of range and cannot interfere.
	var hold_zone := _build_hold_zone()
	scene.add_child(hold_zone)
	hold_zone.global_position = Vector3(0.0, 1.0, 20.0)
	player.global_position = Vector3(0.0, 1.0, 20.0)
	await _frames(15)

	_send(KEY_E, true)
	# ~15 physics frames in is roughly 40% through a 0.5s hold.
	await _frames(15)
	await _shot("2_prompt_holding.png")
	_send(KEY_E, false)
	await _frames(8)

	# ---- unavailable (disabled) ----------------------
	# Back at the well, which is the interaction the design cares about.
	player.global_position = Vector3(3, 1.0, -3)
	await _frames(15)
	var zone := scene.get_node_or_null("TestInteractable") as InteractionZone
	zone.interactable.enabled = false
	await _frames(8)
	await _shot("3_prompt_unavailable.png")
	zone.interactable.enabled = true
	await _frames(8)

	# ---- gone ----------------------------------------
	player.global_position = Vector3(-15, 1.0, -15)
	await _frames(15)
	await _shot("4_prompt_gone.png")

	# ---- rest ----------------------------------------
	# Press E at the well: the scripted walk runs, then resting opens
	# the full-screen rest menu. Captured with the menu up.
	player.global_position = Vector3(3, 1.0, -3)
	await _frames(15)
	_send(KEY_E, true)
	await _frames(4)
	_send(KEY_E, false)

	var menu := scene.get_node_or_null("RestMenu") as CanvasLayer
	var walked := 0
	while walked < 240 and menu != null and not bool(menu.call("is_open")):
		await physics_frame
		walked += 1
	print("  rest menu open after ", walked, " frames; player at ", player.global_position)
	if menu == null or not bool(menu.call("is_open")):
		print("FAIL - rest menu never opened")
		_fail = true
	else:
		await _frames(4)
		await _shot("5_rest_menu.png")

	print("=== DONE ===")
	quit(0 if not _fail else 1)


func _build_hold_zone() -> InteractionZone:
	var zone := InteractionZone.new()
	zone.collision_layer = 0
	zone.collision_mask = 2

	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 1.5
	shape.shape = sphere
	zone.add_child(shape)

	var data := Interactable.new()
	data.prompt_text = "Open the chest"
	data.hold_duration = 0.5
	data.interaction_range = 3.0
	zone.interactable = data

	return zone


func _send(code: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _icon_name() -> String:
	var pm := root.get_node_or_null(^"PromptManager")
	if pm == null:
		return "<no PromptManager>"
	match int(pm.get("icons")):
		0: return "AUTOMATIC"
		1: return "XBOX"
		2: return "SONY"
		3: return "NINTENDO"
		4: return "KEYBOARD"
	return "?"
