class_name PlayerInteractor
extends Node

# ==================================================
# PLAYER INTERACTOR
#
# Owns the interact key and decides what it means.
# Zones push themselves in on Area3D enter/exit (see
# InteractionZone); this node picks the nearest
# targetable zone in range every physics frame, fires
# it on press or hold, and reports the current target
# so the prompt can follow along.
#
# It lives under the Player, so it inherits the Player's
# pause state: opening a paused menu (InventoryMenu)
# stops this node, which is exactly the gating we want
# while the tree is paused. `busy` covers the case where
# the menu is open but the tree is not.
# ==================================================

signal target_changed(zone: InteractionZone)

## progress is 0..1 while active, and 0 again when the hold ends.
## `active` is what the prompt keys off: a zero-progress emit also
## fires on press, so progress alone cannot mean "show the bar".
signal hold_changed(progress: float, active: bool)

@export var interact_action: StringName = &"interact"

## Refuse to fire while CombatController is mid-swing.
@export var block_while_attacking: bool = true

## Only needed if a line-of-sight check is added later.
@export var camera_path: NodePath = ^"../CameraPivot/SpringArm3D/Camera3D"

var _zones: Array[InteractionZone] = []

## Nearest targetable zone in range, or null.
var current: InteractionZone = null

## Set by dialogue / menus to lock out world interaction.
var busy: bool = false

var _hold_progress: float = 0.0
var _holding: bool = false
var _resolved_available: bool = false
var _combat: Node = null
var _camera: Camera3D = null

# ---------- Approach ----------
# A press on a zone with a stand spot walks the player there first, so
# "rest at the well" ends with the player standing at the well instead
# of wherever they happened to be standing when they pressed.

## Metres per second while walking up to a stand spot.
const APPROACH_SPEED: float = 4.0

## Close enough to call it arrived.
const APPROACH_ARRIVE: float = 0.15

## Give up rather than softlock if the spot can never be reached.
const APPROACH_TIMEOUT: float = 4.0

## Jog blend so the walk animates instead of sliding on idle feet.
const APPROACH_WALK_BLEND: float = 5.0

var _approaching: bool = false
var _approach_zone: InteractionZone = null
var _approach_spot: Node3D = null
var _approach_elapsed: float = 0.0

## The zone an active hold belongs to. Held separately from `current`
## because the target may change mid-hold; the interaction that started
## is the one that has to finish (or be abandoned).
var _hold_zone: InteractionZone = null


func _ready() -> void:
	add_to_group(&"player_interactor")
	_ensure_input_actions()

	_combat = get_node_or_null(^"../CombatController")
	_camera = get_node_or_null(camera_path)


func _physics_process(delta: float) -> void:
	_prune()
	_resolve_target()

	# Approach and hold are mutually exclusive: walking up to a stand
	# spot must not also be counting down a hold.
	if _approaching:
		_update_approach(delta)
	else:
		_update_hold(delta)


# ---------- Registration (called by zones) ----------

func register_zone(zone: InteractionZone) -> void:
	if zone == null or not is_instance_valid(zone):
		return
	if not _zones.has(zone):
		_zones.append(zone)
	_resolve_target()


func unregister_zone(zone: InteractionZone) -> void:
	_zones.erase(zone)
	_resolve_target()


func _prune() -> void:
	for i in range(_zones.size() - 1, -1, -1):
		var zone := _zones[i]
		if not is_instance_valid(zone) or zone.is_queued_for_deletion():
			_zones.remove_at(i)


# ---------- Target selection ----------

func _resolve_target() -> void:
	var target := _pick_target()
	var available := target != null and target.is_available()

	# Re-emit on an availability flip even when the zone itself
	# did not change, so the prompt can go grey and come back
	# when a cooldown ends.
	if target != current or available != _resolved_available:
		current = target
		_resolved_available = available
		target_changed.emit(current)


func _pick_target() -> InteractionZone:
	var player := get_parent()
	if player == null:
		return null

	var origin: Vector3 = player.global_position
	var best: InteractionZone = null
	var best_dist := INF

	for zone in _zones:
		if not zone.is_targetable():
			continue
		var dist := origin.distance_to(zone.global_position)
		if dist > zone.interactable.interaction_range:
			continue
		if dist < best_dist:
			best_dist = dist
			best = zone

	return best


# ---------- Input ----------

func _unhandled_input(event: InputEvent) -> void:
	if busy:
		return
	if event.is_action_pressed(interact_action):
		_on_press()
	elif event.is_action_released(interact_action):
		_on_release()


func _on_press() -> void:
	if _approaching:
		# A second press while already walking changes nothing; the walk
		# the player asked for is in progress.
		return

	var zone := current
	if zone == null or not zone.is_available():
		return

	# A stand spot means "go there first, then do it". The walk and the
	# interaction are one gesture, so the press commits to both.
	var spot := zone.get_stand_spot()
	if spot != null and not _at_stand_spot(zone, spot):
		_start_approach(zone, spot)
		return

	_begin_interaction(zone)


func _begin_interaction(zone: InteractionZone) -> void:
	var hold := zone.interactable.hold_duration
	if hold <= 0.0:
		_try_current(zone)
		return

	_holding = true
	_hold_zone = zone
	_hold_progress = 0.0
	hold_changed.emit(0.0, true)


func _on_release() -> void:
	# A tap commits a press interaction, including the walk up to a well,
	# so letting go never cancels one. Only a hold interaction is undone
	# by releasing early.
	if _approaching:
		if _approach_zone != null and _approach_zone.is_holding_required():
			_cancel_approach()
		return

	if not _holding:
		return
	_holding = false
	_hold_zone = null
	_hold_progress = 0.0
	hold_changed.emit(0.0, false)


# ---------- Approach ----------

func _at_stand_spot(zone: InteractionZone, spot: Node3D) -> bool:
	if not is_instance_valid(spot) or get_parent() == null:
		return true
	return _flat_distance(get_parent() as Node3D, spot) <= APPROACH_ARRIVE


func _flat_distance(a: Node3D, b: Node3D) -> float:
	var delta := b.global_position - a.global_position
	delta.y = 0.0
	return delta.length()


func _start_approach(zone: InteractionZone, spot: Node3D) -> void:
	# The walk needs the player controller's scripted-movement hook.
	# Without it there is no way to steer, so fall back to firing in
	# place rather than stranding the player mid-walk.
	var player := get_parent()
	if (
		player == null
		or not player.has_method("set_control_locked")
		or not player.has_method("face_towards")
	):
		_begin_interaction(zone)
		return

	_approaching = true
	_approach_zone = zone
	_approach_spot = spot
	_approach_elapsed = 0.0


func _update_approach(delta: float) -> void:
	_approach_elapsed += delta

	var player := get_parent() as Node3D
	var zone := _approach_zone
	var spot := _approach_spot

	var give_up := (
		player == null
		or zone == null
		or not zone.is_targetable()
		or spot == null
		or not is_instance_valid(spot)
		or busy
		or _approach_elapsed > APPROACH_TIMEOUT
	)
	if give_up:
		_cancel_approach()
		return

	if _flat_distance(player, spot) <= APPROACH_ARRIVE:
		_arrive(zone, spot)
		return

	var to_spot := spot.global_position - player.global_position
	to_spot.y = 0.0

	player.global_position += to_spot.normalized() * minf(
		APPROACH_SPEED * delta, to_spot.length()
	)

	# Called after the player's own physics step, so these stick for the
	# frame: control stays locked and the model keeps turning to face it.
	player.face_towards(spot.global_position)
	player.set_control_locked(true, APPROACH_WALK_BLEND)


func _arrive(zone: InteractionZone, spot: Node3D) -> void:
	var player := get_parent() as Node3D
	if player != null:
		# Settle exactly on the spot so the interaction plays from where
		# the artist put it, not a few centimetres short.
		player.global_position = Vector3(
			spot.global_position.x,
			player.global_position.y,
			spot.global_position.z
		)

	_approaching = false
	_approach_zone = null
	_approach_spot = null
	_approach_elapsed = 0.0
	_set_control_locked(false)

	# Re-read availability: the walk may have outlasted a cooldown, and
	# a zone consumed by something else must not fire now.
	if zone.is_available():
		_begin_interaction(zone)


func _cancel_approach() -> void:
	_approaching = false
	_approach_zone = null
	_approach_spot = null
	_approach_elapsed = 0.0
	_set_control_locked(false)


func _set_control_locked(locked: bool) -> void:
	var player := get_parent()
	if player != null and player.has_method("set_control_locked"):
		player.call("set_control_locked", locked)


func _update_hold(delta: float) -> void:
	if not _holding:
		return

	var zone := _hold_zone

	# Released out of range, or the zone went unavailable mid-hold.
	if zone == null or not is_instance_valid(zone) or not zone.is_available():
		_holding = false
		_hold_zone = null
		_hold_progress = 0.0
		hold_changed.emit(0.0, false)
		return

	var hold := zone.interactable.hold_duration
	_hold_progress = minf(1.0, _hold_progress + delta / maxf(hold, 0.001))
	hold_changed.emit(_hold_progress, true)

	if _hold_progress >= 1.0:
		_holding = false
		_hold_zone = null
		_hold_progress = 0.0
		_try_current(zone)
		# Always close the bar, even if the interaction was refused
		# (attacking, cooldown): leaving it stuck at full reads as
		# "still charging".
		hold_changed.emit(0.0, false)


func _try_current(zone: InteractionZone = null) -> void:
	# Explicit zone when the interaction was started somewhere specific
	# (arriving at a stand spot); otherwise the current target.
	var target := zone if zone != null else current
	if target == null or not target.is_available():
		return
	if not _can_interact_now():
		return

	target.try_interact(get_parent())
	# A consumed or cooldown zone drops out of target selection
	# on the next physics frame, so the prompt follows on its own.


func _can_interact_now() -> bool:
	if not block_while_attacking:
		return true
	if _combat == null or not is_instance_valid(_combat):
		return true
	return not bool(_combat.get("attacking"))


# ---------- Helpers ----------

# Safety net, same pattern as EquipmentController.
# The action normally lives in project.godot; register it at
# runtime too so a lost project file can't break interaction.
func _ensure_input_actions() -> void:
	if InputMap.has_action(interact_action):
		return

	InputMap.add_action(interact_action, 0.2)

	var key := InputEventKey.new()
	key.physical_keycode = KEY_E
	InputMap.action_add_event(interact_action, key)

	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_A
	InputMap.action_add_event(interact_action, pad)

	# ActionPrompt caches icons at ready; make it re-read now that
	# the action exists. Same reason EquipmentController doesn't
	# need this: its actions aren't used by PromptManager.
	var prompt_manager := get_tree().get_first_node_in_group(&"prompt_manager")
	if prompt_manager != null:
		prompt_manager.call(&"refresh")
	else:
		var root := get_tree().root
		var pm := root.get_node_or_null(^"PromptManager")
		if pm != null:
			pm.call(&"refresh")
