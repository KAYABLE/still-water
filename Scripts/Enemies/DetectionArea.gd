extends Area3D

# Reusable proximity detector.
# Emits signals when a body from `target_group` enters or leaves the area.
# Attach to an Area3D with a CollisionShape3D and set collision_mask to the
# target's collision layer (player = layer 2 -> mask value 2).

signal target_entered(target: Node3D)
signal target_exited(target: Node3D)

@export var target_group: StringName = &"player"


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group(target_group):
		target_entered.emit(body)


func _on_body_exited(body: Node3D) -> void:
	if body.is_in_group(target_group):
		target_exited.emit(body)
