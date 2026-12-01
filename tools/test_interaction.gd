extends SceneTree

# ==================================================
# INTERACTION SMOKE TEST
#
# Loads the real test map headless and walks the whole
# interaction loop end to end:
#
#   1. wiring    interactor, groups, input, theme, well, rest menu
#   2. target    a zone in range is selected, prompt follows
#   3. prepare   damage the player, kill the dummy
#   4. approach  press E walks the player to the stand spot
#   5. rest      heal + resurrect + rest menu, tree paused
#   6. leave     close the menu, walk away, prompt hides
#   7. unavail.  prompt greys and refuses the press
#   8. hold      the hold machinery still works for other zones
#
#   godot --headless --path <project> \
#     --script res://tools/test_interaction.gd
#
# Exit codes: 0 pass, 1 fail, 2 timeout.
# ==================================================

const MAP := "res://Scenes/Map/test_map.tscn"
const TIMEOUT_SECS := 60.0

## World position of Scenes/Map/test_map's TestInteractable/StandSpot.
const STAND_SPOT := Vector3(1.9, 0.0, -3.0)
## Well centre, and where the player starts the approach from.
const WELL := Vector3(3.0, 1.0, -3.0)
const APPROACH_START := Vector3(0.5, 1.0, -3.0)

var _failures: Array[String] = []
var _done := false


func _initialize() -> void:
	create_timer(TIMEOUT_SECS).timeout.connect(_on_timeout)
	_run()


func _on_timeout() -> void:
	if _done:
		return
	print("FAIL (timeout after %.0fs)" % TIMEOUT_SECS)
	quit(2)


func _finish() -> void:
	_done = true
	if _failures.is_empty():
		print("")
		print("=== INTERACTION TEST: ALL PASS ===")
		quit(0)
	else:
		print("")
		print("=== INTERACTION TEST: %d FAILURE(S) ===" % _failures.size())
		for f in _failures:
			print("  FAIL: ", f)
		quit(1)


func _check(cond: bool, what: String) -> void:
	if cond:
		print("  ok   - ", what)
	else:
		_failures.append(what)
		print("  FAIL - ", what)


func _frames(count: int) -> void:
	# Physics frames, not idle frames: target resolution, the approach
	# walk and hold timing all run in _physics_process.
	for i in count:
		await physics_frame


func _wait_for(pred: Callable, max_frames: int) -> int:
	var i := 0
	while i < max_frames and not bool(pred.call()):
		await physics_frame
		i += 1
	return i


func _press(code: Key) -> void:
	# Through the real input pipeline, so ActionPrompt and
	# PromptManager's device monitor see it exactly as they would in play.
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.pressed = true
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _release(code: Key) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.pressed = false
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _flat_close(a: Vector3, b: Vector3, tolerance: float) -> bool:
	var d := a - b
	d.y = 0.0
	return d.length() <= tolerance


func _run() -> void:
	print("=== INTERACTION TEST ===")

	# ---- 1. wiring ------------------------------------
	print("[1] wiring")

	var packed := load(MAP) as PackedScene
	if packed == null:
		_failures.append("could not load " + MAP)
		_finish()
		return

	var scene: Node = packed.instantiate()
	root.add_child(scene)
	await _frames(3)

	var player := scene.get_node_or_null("Player") as Node3D
	_check(player != null, "Player exists in map")
	if player == null:
		_finish()
		return

	var interactor := player.get_node_or_null("PlayerInteractor") as PlayerInteractor
	_check(interactor != null, "PlayerInteractor is a child of Player")
	if interactor == null:
		_finish()
		return

	_check(
		get_first_node_in_group("player_interactor") == interactor,
		"PlayerInteractor registered in group 'player_interactor'"
	)
	_check(player.is_in_group("player"), "Player is in group 'player'")
	_check(InputMap.has_action("interact"), "input action 'interact' exists")

	var bound := InputMap.action_get_events("interact")
	_check(
		bound.any(func(e): return e is InputEventKey),
		"'interact' has a keyboard binding"
	)
	_check(
		bound.any(func(e): return e is InputEventJoypadButton),
		"'interact' has a joypad binding (so ActionPrompt can show a pad icon)"
	)

	var hud := scene.get_node_or_null("Hud") as CanvasLayer
	_check(hud != null, "HUD exists")

	var prompt: Control = null
	if hud != null:
		prompt = hud.get_node_or_null("Root/InteractionPrompt") as Control
	_check(prompt != null, "InteractionPrompt is parented under Hud/Root")

	var theme_path := str(ProjectSettings.get_setting("gui/theme/custom", ""))
	_check(theme_path != "", "project gui/theme/custom is set")
	var theme: Resource = load(theme_path) if theme_path != "" else null
	_check(theme is Theme, "gui/theme/custom loads as a Theme")

	var zone := scene.get_node_or_null("TestInteractable") as InteractionZone
	_check(zone != null, "TestInteractable zone exists in map")
	if zone == null or prompt == null:
		_finish()
		return

	_check(zone is WellZone, "the well runs well_zone.gd")
	_check(zone.interactable != null, "zone has an Interactable resource")
	if zone.interactable == null:
		_finish()
		return
	_check(
		zone.interactable.prompt_text == "Rest at the Well",
		"prompt_text came through as '%s'" % zone.interactable.prompt_text
	)
	_check(
		zone.interactable.hold_duration == 0.0,
		"rest is a press, not a hold"
	)

	var spot := zone.get_stand_spot()
	_check(spot != null, "stand spot resolved from stand_spot_path")
	if spot == null:
		_finish()
		return
	_check(
		_flat_close(spot.global_position, STAND_SPOT, 0.01),
		"stand spot is where the map put it (%s)" % spot.global_position
	)

	var rest_menu := scene.get_node_or_null("RestMenu") as CanvasLayer
	_check(rest_menu != null, "RestMenu exists in map")
	_check(
		rest_menu != null and rest_menu.is_in_group("rest_menu"),
		"RestMenu registered in group 'rest_menu'"
	)
	_check(
		rest_menu != null and not bool(rest_menu.call("is_open")),
		"rest menu starts closed"
	)

	var dummy := scene.get_node_or_null("Dummy") as Node3D
	_check(dummy != null, "Dummy exists in map")
	_check(
		dummy != null and dummy.is_in_group("resurrectable"),
		"Dummy registered in group 'resurrectable'"
	)

	# ---- 2. target selection --------------------------
	print("[2] target selection")

	var interacted_fired := [false]
	zone.interacted.connect(func(_who): interacted_fired[0] = true)

	_check(interactor.current == null, "no target while out of range")
	_check(not prompt.visible, "prompt hidden while out of range")

	player.global_position = APPROACH_START
	await _frames(12)

	_check(interactor.current == zone, "zone selected as current target")
	_check(prompt.visible, "prompt shown once in range")

	var prompt_label := prompt.get_node("Center/Box/Panel/Row/Texts/PromptText") as Label
	_check(
		prompt_label != null and prompt_label.text == "Rest at the Well",
		"prompt text matches the zone's interactable"
	)

	var sub_text := prompt.get_node("Center/Box/Panel/Row/Texts/SubText") as Label
	var hold_bar := prompt.get_node("Center/Box/HoldBar") as ProgressBar
	var key_icon := prompt.get_node("Center/Box/Panel/Row/KeyIcon") as TextureRect
	_check(key_icon != null, "key icon node present")
	_check(
		hold_bar != null and not hold_bar.visible,
		"hold bar hidden for a press interaction"
	)
	_check(
		sub_text != null and sub_text.text == "Interact",
		"sub-line says 'Interact' for a press interaction (got '%s')"
			% (sub_text.text if sub_text else "<null>")
	)

	# ---- 3. prepare -----------------------------------
	print("[3] prepare")

	var health := player.get_node_or_null("PlayerHealth")
	var stamina := player.get_node_or_null("PlayerStamina")
	_check(health != null and stamina != null, "PlayerHealth and PlayerStamina present")

	health.call("take_damage", 30.0)
	_check(
		float(health.get("health")) < float(health.get("max_health")),
		"player damaged before resting (%s / %s)" % [
			health.get("health"), health.get("max_health")
		]
	)
	# Spent hard rather than merely below max: stamina regenerates on its
	# own, so it has to be knocked down far enough that only a real rest
	# could bring it back to full inside this test's window.
	stamina.call("spend", 110.0)
	_check(
		float(stamina.get("stamina")) < float(stamina.get("max_stamina")),
		"stamina spent before resting (%s / %s)" % [
			stamina.get("stamina"), stamina.get("max_stamina")
		]
	)

	dummy.call("take_damage", float(dummy.get("max_health")) + 1.0)
	_check(bool(dummy.get("dead")), "dummy killed before resting")

	# ---- 4. approach ----------------------------------
	print("[4] approach")

	_press(KEY_E)
	await _frames(3)

	_check(
		not bool(interacted_fired[0]),
		"does not fire on press — walks to the stand spot first"
	)
	_check(
		bool(player.get("input_locked")),
		"player input locked while the scripted walk runs"
	)

	var walked := await _wait_for(
		func(): return _flat_close(player.global_position, STAND_SPOT, 0.05),
		180
	)
	_check(
		walked < 180,
		"player reached the stand spot (frames waited: %d)" % walked
	)
	_check(
		_flat_close(player.global_position, STAND_SPOT, 0.05),
		"player is standing at the well (at %s)" % player.global_position
	)

	# ---- 5. rest --------------------------------------
	print("[5] rest")

	var fired := await _wait_for(func(): return bool(interacted_fired[0]), 120)
	_check(
		fired < 120,
		"zone.interacted fired on arrival (frames waited: %d)" % fired
	)

	_check(
		float(health.get("health")) == float(health.get("max_health")),
		"health fully restored (%s / %s)" % [
			health.get("health"), health.get("max_health")
		]
	)
	_check(
		float(stamina.get("stamina")) == float(stamina.get("max_stamina")),
		"stamina fully restored (%s / %s)" % [
			stamina.get("stamina"), stamina.get("max_stamina")
		]
	)

	_check(not bool(dummy.get("dead")), "dead dummy resurrected")
	_check(
		float(dummy.get("health")) == float(dummy.get("max_health")),
		"resurrected dummy is back at full health"
	)
	_check(bool(dummy.visible), "resurrected dummy is visible again")
	_check(
		dummy.global_position.distance_to(dummy.get("home_position")) < 0.01,
		"resurrected dummy is back at its spawn point"
	)
	_check(
		dummy.collision_layer != 0 and dummy.collision_mask != 0,
		"resurrected dummy collides again"
	)

	var menu_opened := await _wait_for(
		func(): return rest_menu != null and bool(rest_menu.call("is_open")),
		300
	)
	_check(
		menu_opened < 300,
		"well menu opened once seated (frames waited: %d)" % menu_opened
	)
	_check(paused, "tree paused while resting")
	_check(
		bool(player.get("input_locked")),
		"player control locked while seated at the well"
	)

	var animator := player.get_node_or_null("Animator")
	_check(animator != null, "Animator present on the player")
	_check(
		animator != null and bool(animator.call("is_resting")),
		"player is playing the sitting animation"
	)

	var rest_frame := rest_menu.get_node("Root/Frame") as Control
	_check(
		rest_frame != null and rest_frame.anchor_left == 0.0 and rest_frame.anchor_right == 0.0,
		"well menu is docked to the left side of the screen"
	)
	_check(
		rest_frame != null and rest_frame.get_node("Margin/VBox/Rows/ExitButton") != null,
		"well menu shows the Exit Well row"
	)
	_check(
		prompt != null and not prompt.visible,
		"interaction prompt yields while the rest menu is open"
	)

	# ---- 6. leave -------------------------------------
	print("[6] leave")

	rest_menu.call("close")
	await _frames(3)
	_check(not bool(rest_menu.call("is_open")), "rest menu closed")
	_check(not paused, "tree unpaused after leaving")
	_check(
		prompt.visible,
		"interaction prompt repaints once the rest menu closes"
	)

	var stood := await _wait_for(
		func(): return not bool(player.get("input_locked")),
		240
	)
	_check(stood < 240, "player stood back up (frames waited: %d)" % stood)
	_check(
		animator != null and not bool(animator.call("is_resting")),
		"sitting animation ended after standing"
	)

	player.global_position = Vector3(-15, 1.0, -15)
	await _frames(12)

	_check(interactor.current == null, "target cleared once out of range")
	_check(not prompt.visible, "prompt hidden once out of range")

	# ---- 7. unavailable ------------------------------
	print("[7] unavailable")

	player.global_position = APPROACH_START
	await _frames(12)
	_check(interactor.current == zone, "target re-acquired on return")

	zone.interactable.enabled = false
	await _frames(6)

	_check(prompt.visible, "prompt stays up while the target is unavailable")
	_check(
		prompt_label.text == "Rest at the Well",
		"text is unchanged when unavailable"
	)
	_check(
		prompt_label.get_theme_color("font_color") == UIStyle.WHISPER,
		"prompt text drops to whisper when unavailable"
	)
	_check(
		sub_text.get_theme_color("font_color") == UIStyle.WHISPER,
		"sub-line drops to whisper when unavailable"
	)
	_check(
		key_icon.self_modulate == UIStyle.KEYCAP * UIStyle.GOLD_DIM,
		"key icon dims when unavailable"
	)

	interacted_fired[0] = false
	_press(KEY_E)
	await _frames(6)
	_check(
		not bool(interacted_fired[0]),
		"pressing while unavailable does not fire the zone"
	)
	_check(not bool(player.get("input_locked")), "unavailable press does not start a walk")

	zone.interactable.enabled = true
	await _frames(6)
	_check(
		prompt_label.get_theme_color("font_color") == UIStyle.IVORY,
		"prompt returns to ivory when availability is restored"
	)
	_check(
		key_icon.self_modulate == UIStyle.KEYCAP,
		"key icon returns to full tint when availability is restored"
	)

	# ---- 8. hold still works -------------------------
	print("[8] hold framework")

	var hold_zone := _build_hold_zone()
	scene.add_child(hold_zone)
	hold_zone.global_position = Vector3(0.0, 1.0, 20.0)

	var hold_fired := [false]
	hold_zone.interacted.connect(func(_who): hold_fired[0] = true)

	player.global_position = Vector3(0.0, 1.0, 20.0)
	await _frames(12)
	_check(interactor.current == hold_zone, "hold zone selected as target")

	_press(KEY_E)
	await _frames(4)
	_check(
		not bool(hold_fired[0]),
		"hold zone does not fire on press alone"
	)
	_check(
		not bool(player.get("input_locked")),
		"a zone with no stand spot does not walk the player"
	)

	var held := await _wait_for(func(): return bool(hold_fired[0]), 120)
	_check(
		held < 120,
		"hold zone fired after holding (frames waited: %d)" % held
	)

	_release(KEY_E)
	hold_zone.queue_free()
	await _frames(3)

	_finish()


func _build_hold_zone() -> InteractionZone:
	# Built in code rather than placed in the map: it exists to prove the
	# hold machinery still works now that the well is a press, without
	# cluttering the test map with a second prop.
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
