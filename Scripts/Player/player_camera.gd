extends Node3D

@export var sensitivity: float = 0.002
@export var min_pitch: float = -40.0
@export var max_pitch: float = 60.0
 
@export_group("Lock On")
@export var lock_turn_speed: float = 12.0
@export var lock_target_height_offset: float = 1.0
## Extra downward tilt while locked. Negative looks further down, so
## the target sits above centre and the ground under it stays readable.
@export var lock_pitch_bias_deg: float = -2.5
@export var lock_pivot_height: float = 2.0
@export var lock_camera_distance: float = 5.2
## Lateral offset from the pivot, in the pivot's local right. Positive
## puts the camera over the player's right shoulder, so the character
## sits left of centre and the target is not hidden behind them.
@export var lock_shoulder_offset: float = 0.55
@export var lock_height_lerp_speed: float = 10.0

## Editable stand-in for the lock-on framing: move/preview this camera
## in the player scene to design the shot. Its position (in player
## space) sets pivot height + arm distance while locked; its transform
## never renders (current = false).
@export var lock_camera_path: NodePath = ^"../LockOnCamera"

@onready var spring_arm: SpringArm3D = $SpringArm3D

var yaw: float = 0.0
var pitch: float = 0.0

var lock_target: Node3D = null

var _base_position: Vector3
var _base_spring_length: float


func _ready() -> void:
	_base_position = position
	_base_spring_length = spring_arm.spring_length
	yaw = rotation.y
	pitch = spring_arm.rotation.x
	_apply_editable_lock_camera()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Pulls the lock-on framing off the LockOnCamera node so the shot can
## be edited visually in the editor instead of nudging the exports.
## Y becomes the pivot height, the horizontal offset from the pivot
## becomes the spring-arm length. Falls back to the exported values
## when the node is missing or parked at a degenerate spot.
func _apply_editable_lock_camera() -> void:
	var lock_cam := get_node_or_null(lock_camera_path) as Node3D
	if lock_cam == null:
		return

	var local := lock_cam.position - Vector3(_base_position.x, 0.0, _base_position.z)
	if local.y > 0.2:
		lock_pivot_height = local.y

	lock_shoulder_offset = local.x

	var flat := Vector2(local.x, local.z).length()
	if flat > 0.5:
		lock_camera_distance = flat


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if lock_target != null:
			return

		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			yaw -= event.relative.x * sensitivity
			pitch -= event.relative.y * sensitivity

			pitch = clampf(
				pitch,
				deg_to_rad(min_pitch),
				deg_to_rad(max_pitch)
			)

			rotation.y = yaw
			spring_arm.rotation.x = pitch


func _process(delta: float) -> void:
	_update_lock_framing(delta)

	if lock_target == null:
		return

	if not is_instance_valid(lock_target):
		lock_target = null
		return

	var aim_point := (
		lock_target.global_position
		+ Vector3.UP * lock_target_height_offset
	)

	var to_target := aim_point - global_position
	var horizontal := Vector2(to_target.x, to_target.z).length()

	if horizontal < 0.001:
		return

	var desired_yaw := atan2(-to_target.x, -to_target.z)
	var desired_pitch := atan2(to_target.y, horizontal)

	# Tilt the view down so the target sits above center and stays visible.
	desired_pitch += deg_to_rad(lock_pitch_bias_deg)

	desired_pitch = clampf(
		desired_pitch,
		deg_to_rad(min_pitch),
		deg_to_rad(max_pitch)
	)

	var weight := 1.0 - exp(-lock_turn_speed * delta)

	yaw = lerp_angle(yaw, desired_yaw, weight)
	pitch = lerpf(pitch, desired_pitch, weight)

	rotation.y = yaw
	spring_arm.rotation.x = pitch


func _update_lock_framing(delta: float) -> void:
	var locked := is_instance_valid(lock_target)

	var target_height := (
		lock_pivot_height if locked else _base_position.y
	)
	var target_distance := (
		lock_camera_distance if locked else _base_spring_length
	)
	var target_shoulder := lock_shoulder_offset if locked else 0.0

	var weight := 1.0 - exp(-lock_height_lerp_speed * delta)

	if not is_equal_approx(position.y, target_height):
		position.y = lerpf(position.y, target_height, weight)

	if not is_equal_approx(spring_arm.spring_length, target_distance):
		spring_arm.spring_length = lerpf(
			spring_arm.spring_length, target_distance, weight
		)

	# Slide onto the shoulder and back to centre, never snap: the lock
	# transition should read as one continuous move with the height and
	# distance lerps above.
	if not is_equal_approx(spring_arm.position.x, target_shoulder):
		spring_arm.position.x = lerpf(
			spring_arm.position.x, target_shoulder, weight
		)


func set_lock_target(target: Node3D) -> void:
	lock_target = target


func clear_lock_target() -> void:
	lock_target = null


func is_locked() -> bool:
	return lock_target != null
