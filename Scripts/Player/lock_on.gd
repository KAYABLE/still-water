extends Node

signal lock_on_changed(target: Node3D)

@export var lock_on_range: float = 12.0
@export var break_range: float = 15.0
@export var target_height_offset: float = 1.0

@export_group("Wiring")
@export var player_path: NodePath = ^".."
@export var camera_path: NodePath = ^"../CameraPivot"

var current_target: Node3D = null

var player: Node3D
var camera_controller: Node


func _ready() -> void:
	player = get_node_or_null(player_path) as Node3D
	camera_controller = get_node_or_null(camera_path)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("lock_on") and not event.is_echo():
		toggle_lock()


func _physics_process(_delta: float) -> void:
	if current_target == null:
		return

	if not is_valid_target(current_target):
		_clear_lock()
		return

	if player != null and _flat_distance_to(current_target) > break_range:
		_clear_lock()


# ==================================================
# PUBLIC
# ==================================================

func is_locked() -> bool:
	return current_target != null


func get_target() -> Node3D:
	return current_target


func toggle_lock() -> void:
	if current_target != null:
		_clear_lock()
		return

	var target := _acquire_target()
	if target != null:
		_set_lock(target)


## Public break, used when the player dies: the camera should not keep
## staring at an enemy after the character is gone.
func clear_lock() -> void:
	if current_target != null:
		_clear_lock()


# ==================================================
# ACQUISITION
# ==================================================

func _acquire_target() -> Node3D:
	var best: Node3D = null
	var best_distance: float = INF

	var origin: Vector3 = player.global_position if player != null else Vector3.ZERO

	for node in get_tree().get_nodes_in_group("enemies"):
		if not (node is Node3D):
			continue

		var enemy := node as Node3D

		if not is_valid_target(enemy):
			continue

		var to_enemy := enemy.global_position - origin
		to_enemy.y = 0.0

		var distance := to_enemy.length()
		if distance > lock_on_range:
			continue

		# Nearest enemy to the player wins, regardless of facing.
		if distance < best_distance:
			best_distance = distance
			best = enemy

	return best


# ==================================================
# VALIDATION
# ==================================================

func is_valid_target(target: Node3D) -> bool:
	if target == null or not is_instance_valid(target):
		return false

	if target.is_queued_for_deletion():
		return false

	if not target.is_in_group("enemies"):
		return false

	# Do not assume every enemy exposes the same API.
	if target.has_method("is_alive") and not bool(target.call("is_alive")):
		return false

	if target.has_method("is_dead") and bool(target.call("is_dead")):
		return false

	var hp = target.get("health")
	if typeof(hp) == TYPE_FLOAT or typeof(hp) == TYPE_INT:
		if float(hp) <= 0.0:
			return false

	return true


func _flat_distance_to(target: Node3D) -> float:
	if player == null:
		return Vector3.ZERO.distance_to(target.global_position)

	var a := player.global_position
	var b := target.global_position
	a.y = 0.0
	b.y = 0.0
	return a.distance_to(b)


# ==================================================
# STATE
# ==================================================

func _set_lock(target: Node3D) -> void:
	current_target = target

	if camera_controller != null and camera_controller.has_method("set_lock_target"):
		camera_controller.call("set_lock_target", target)

	if player != null and player.has_method("set_lock_target"):
		player.call("set_lock_target", target)

	lock_on_changed.emit(target)


func _clear_lock() -> void:
	current_target = null

	if camera_controller != null and camera_controller.has_method("clear_lock_target"):
		camera_controller.call("clear_lock_target")

	if player != null and player.has_method("clear_lock_target"):
		player.call("clear_lock_target")

	lock_on_changed.emit(null)
