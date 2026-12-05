extends CanvasLayer

@export var player_health_path: NodePath
@export var player_stamina_path: NodePath
@export var lock_on_path: NodePath = ^"../Player/LockOn"
@export var camera_path: NodePath = ^"../Player/CameraPivot/SpringArm3D/Camera3D"

@onready var health_bar: ProgressBar = $Root/PlayerHUD/HealthBar
@onready var stamina_bar: ProgressBar = $Root/PlayerHUD/StaminaBar
@onready var lock_reticle: LockOnReticle = $Root/LockOnReticle

var lock_on: Node
var camera: Camera3D
var lock_target: Node3D = null



func _ready() -> void:
	# Dialogue hides the whole HUD group so the box never closes over the
	# equipment quick-slots; see dialogue_box.gd.
	add_to_group(&"hud")

	var hp = get_node_or_null(player_health_path)
	if hp == null or not hp.has_signal("health_changed"):
		hp = get_node_or_null("../Player/PlayerHealth")
	if hp == null or not hp.has_signal("health_changed"):
		var root = get_tree().root
		hp = root.find_child("PlayerHealth", true, false)

	var sp = get_node_or_null(player_stamina_path)
	if sp == null or not sp.has_signal("stamina_changed"):
		sp = get_node_or_null("../Player/PlayerStamina")
	if sp == null or not sp.has_signal("stamina_changed"):
		var root = get_tree().root
		sp = root.find_child("PlayerStamina", true, false)

	print("HP path: ", player_health_path)
	print("HP node: ", hp)
	print("HP script: ", hp.get_script() if hp else "NULL")

	print("SP path: ", player_stamina_path)
	print("SP node: ", sp)
	print("SP script: ", sp.get_script() if sp else "NULL")

	if hp == null:
		push_error("HUD: PlayerHealth path is invalid.")
	elif not hp.has_signal("health_changed"):
		push_error("HUD: Assigned health node has no health_changed signal.")
	else:
		hp.health_changed.connect(_on_health_changed)
		_on_health_changed(hp.health, hp.max_health)

	if sp == null:
		push_error("HUD: PlayerStamina path is invalid.")
	elif not sp.has_signal("stamina_changed"):
		push_error("HUD: Assigned stamina node has no stamina_changed signal.")
	else:
		sp.stamina_changed.connect(_on_stamina_changed)
		_on_stamina_changed(sp.stamina, sp.max_stamina)

	lock_on = get_node_or_null(lock_on_path)
	camera = get_node_or_null(camera_path) as Camera3D

	if lock_on != null and lock_on.has_signal("lock_on_changed"):
		lock_on.connect("lock_on_changed", _on_lock_on_changed)
	else:
		push_warning("HUD: LockOn controller path is invalid.")


func _process(_delta: float) -> void:
	if lock_reticle == null:
		return

	if lock_target == null or not is_instance_valid(lock_target):
		lock_reticle.hide_reticle()
		return

	if camera == null:
		lock_reticle.hide_reticle()
		return

	var height := 1.0
	if lock_on != null:
		var offset = lock_on.get("target_height_offset")
		if typeof(offset) == TYPE_FLOAT or typeof(offset) == TYPE_INT:
			height = float(offset)

	var aim_point := lock_target.global_position + Vector3.UP * height

	if camera.is_position_behind(aim_point):
		lock_reticle.hide_reticle()
		return

	lock_reticle.show_at(camera.unproject_position(aim_point))


func _on_lock_on_changed(target: Node3D) -> void:
	lock_target = target

	if lock_target == null and lock_reticle != null:
		lock_reticle.hide_reticle()


func _on_health_changed(current: float, maximum: float) -> void:
	health_bar.max_value = maximum
	health_bar.value = current


func _on_stamina_changed(current: float, maximum: float) -> void:
	stamina_bar.max_value = maximum
	stamina_bar.value = current
