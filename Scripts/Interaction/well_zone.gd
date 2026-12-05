class_name WellZone
extends InteractionZone

# ==================================================
# WELL
#
# Press E: walk to the stand spot, face the well, sit
# down, and rest. Resting restores health and stamina,
# brings back every character that died since the last
# rest, and opens the well menu once the character is
# seated.
#
# Rest is deliberately not a hold. Holding says "this
# takes effort"; resting at a well is a deliberate tap
# followed by the world settling back into place.
#
# The hold machinery stays in InteractionZone for
# interactions that should cost something to start
# (chests, levers). A well always has a stand spot,
# because the whole point is ending up at the well.
# ==================================================

signal rested(interactor: Node)

## The rest menu registers itself in this group so any well can open it
## without holding a path into the UI scene.
const REST_MENU_GROUP: StringName = &"rest_menu"

## How many characters were brought back by the most recent rest.
var last_resurrect_count: int = 0

## The interactor currently seated at this well, if any.
var _rest_interactor: Node = null

## A rest sequence (sit / menu / stand up) is in progress. Guards
## against a second press during the sit-down or stand-up.
var _in_rest_sequence: bool = false

var _menu_connected: bool = false


func _execute(interactor: Node) -> void:
	if _in_rest_sequence:
		return

	# Touching a well makes it the death checkpoint from now on. The
	# save manager stores the stand spot in front of it.
	var save_manager := get_node_or_null("/root/SaveManager")
	if save_manager != null and save_manager.has_method("set_checkpoint"):
		save_manager.call("set_checkpoint", self)

	_restore(interactor)
	last_resurrect_count = resurrect_world()
	rested.emit(interactor)
	_begin_rest_sequence(interactor)


# ---------- Sit / menu / stand ----------

## Sits the character down, then opens the menu once they are
## seated. The sit clip itself is the transition, so the menu
## never pops in over a standing pose.
func _begin_rest_sequence(interactor: Node) -> void:
	_in_rest_sequence = true
	_rest_interactor = interactor
	_lock_control(interactor, true)

	var animator := _animator(interactor)
	var sit_time := 0.0
	if animator != null and animator.has_method("sit_at_well"):
		sit_time = float(animator.call("sit_at_well"))

	if sit_time > 0.0:
		await get_tree().create_timer(sit_time).timeout

	if not is_instance_valid(interactor):
		_in_rest_sequence = false
		return

	if animator != null and is_instance_valid(animator) and animator.has_method("hold_rest_pose"):
		animator.call("hold_rest_pose")

	_open_menu(interactor)


## Called when the well menu closes: stand back up, then hand
## control back.
func _on_menu_closed() -> void:
	var interactor := _rest_interactor
	_rest_interactor = null

	if interactor == null or not is_instance_valid(interactor):
		_in_rest_sequence = false
		return

	var animator := _animator(interactor)
	var stand_time := 0.0
	if animator != null and animator.has_method("stand_from_well"):
		stand_time = float(animator.call("stand_from_well"))

	if stand_time > 0.0:
		await get_tree().create_timer(stand_time).timeout

	if animator != null and is_instance_valid(animator) and animator.has_method("end_well_rest"):
		animator.call("end_well_rest")

	if is_instance_valid(interactor):
		_lock_control(interactor, false)

	_in_rest_sequence = false


func _lock_control(interactor: Node, locked: bool) -> void:
	if interactor != null and interactor.has_method("set_control_locked"):
		interactor.call("set_control_locked", locked)


func _animator(interactor: Node) -> Node:
	if interactor == null:
		return null
	return interactor.get_node_or_null(^"Animator")


# ---------- Recovery ----------

func _restore(interactor: Node) -> void:
	# Duck-typed: the interactor hands us whatever it was given, which is
	# the Player. Nothing here assumes a class_name on the player scene.
	var health := (interactor as Node).get_node_or_null(^"PlayerHealth")
	if health != null and health.has_method("heal"):
		health.call("heal", float(health.get("max_health")))

	var stamina := interactor.get_node_or_null(^"PlayerStamina")
	if stamina != null and stamina.has_method("restore"):
		stamina.call("restore", float(stamina.get("max_stamina")))


## Stand every dead character back up at its spawn point. Alive
## characters are left alone, so this is safe to call at any time.
func resurrect_world() -> int:
	var tree := get_tree()
	if tree == null:
		return 0

	var restored := 0
	for node in tree.get_nodes_in_group(&"resurrectable"):
		if not is_instance_valid(node) or not node.has_method("resurrect"):
			continue
		if node.call("resurrect") == true:
			restored += 1
	return restored


# ---------- Menu ----------

func _open_menu(interactor: Node) -> void:
	var tree := get_tree()
	if tree == null:
		return

	var menu := tree.get_first_node_in_group(REST_MENU_GROUP)
	if menu != null:
		if not _menu_connected and menu.has_signal(&"closed"):
			menu.connect(&"closed", _on_menu_closed)
			_menu_connected = true
		if menu.has_method("open"):
			menu.call("open")
	else:
		# Without a menu the character would stay seated and
		# locked, so stand them back up straight away.
		_rest_interactor = null
		if is_instance_valid(interactor):
			_lock_control(interactor, false)
		_in_rest_sequence = false
		# Rest still happened; only the menu is missing. Warn so a
		# forgotten node shows up in the log instead of silently
		# leaving the player standing at a well with no way out.
		push_warning(
			"WellZone: no node in group '%s' — rested, but no rest menu opened."
			% REST_MENU_GROUP
		)
