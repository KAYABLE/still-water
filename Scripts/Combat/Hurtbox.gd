class_name Hurtbox
extends Area3D

# Shared damage receiver. Add this to the player and to enemies so any
# AttackHitbox (for example the sword's Area3D) can damage them.

@export var target_path: NodePath = ^".."

var target: Node


func _ready() -> void:
	add_to_group("hurtboxes")
	monitoring = false
	monitorable = true

	if target_path.is_empty():
		target = get_parent()
	else:
		target = get_node_or_null(target_path)

	if target == null:
		target = get_parent()


func get_target() -> Node:
	if target == null or not is_instance_valid(target):
		target = get_node_or_null(target_path)
		if target == null:
			target = get_parent()

	return target


func apply_hit(amount: float, source: Node = null) -> void:
	var node := get_target()

	if node == null:
		return

	if node.has_method("receive_hit"):
		node.receive_hit(amount, source)
	elif node.has_method("take_damage"):
		node.take_damage(amount)
