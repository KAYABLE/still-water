class_name WellZone
extends InteractionZone

# ==================================================
# WELL
#
# Press E: walk to the stand spot, face the well, then
# rest. Resting restores health and stamina, brings back
# every character that died since the last rest, and
# opens the rest menu.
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


func _execute(interactor: Node) -> void:
	_restore(interactor)
	last_resurrect_count = resurrect_world()
	rested.emit(interactor)
	_open_menu()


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

func _open_menu() -> void:
	var tree := get_tree()
	if tree == null:
		return

	var menu := tree.get_first_node_in_group(REST_MENU_GROUP)
	if menu != null and menu.has_method("open"):
		menu.call("open")
	else:
		# Rest still happened; only the menu is missing. Warn so a
		# forgotten node shows up in the log instead of silently
		# leaving the player standing at a well with no way out.
		push_warning(
			"WellZone: no node in group '%s' — rested, but no rest menu opened."
			% REST_MENU_GROUP
		)
