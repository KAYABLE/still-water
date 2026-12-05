extends Node3D

const HURTBOX_LAYER: int = 1 << 3

@export var damage: float = 25.0

@onready var attack_hitbox: Area3D = $AttackHitbox

var hit_targets: Array[Node] = []
var attacking: bool = false


func _ready() -> void:
	attack_hitbox.monitoring = false
	attack_hitbox.monitorable = false
	attack_hitbox.collision_mask = HURTBOX_LAYER
	attack_hitbox.area_entered.connect(_on_area_entered)
	attack_hitbox.body_entered.connect(_on_body_entered)


func begin_attack() -> void:
	hit_targets.clear()
	attacking = true
	attack_hitbox.set_deferred("monitoring", true)


func end_attack() -> void:
	attack_hitbox.set_deferred("monitoring", false)
	attacking = false


## Area enter signals only fire when something crosses into a live hitbox.
## A target already standing inside the swing when the window opens would
## never emit, so keep sweeping the overlaps while the window is open.
## hit_targets dedupes against the enter signals.
func _physics_process(_delta: float) -> void:
	if not attacking or not attack_hitbox.monitoring:
		return

	for area in attack_hitbox.get_overlapping_areas():
		_on_area_entered(area)
	for body in attack_hitbox.get_overlapping_bodies():
		_on_body_entered(body)


func _on_area_entered(area: Area3D) -> void:
	if not attacking:
		return

	if area in hit_targets:
		return

	if _belongs_to_owner(area):
		return

	hit_targets.append(area)

	if area.has_method("apply_hit"):
		area.apply_hit(damage, self)


func _on_body_entered(body: Node3D) -> void:
	if not attacking:
		return

	if body in hit_targets:
		return

	if _belongs_to_owner(body):
		return

	hit_targets.append(body)

	if body.has_method("receive_hit"):
		body.receive_hit(damage, self)
	elif body.has_method("take_damage"):
		body.take_damage(damage)


func _belongs_to_owner(node: Node) -> bool:
	var target := node

	if node is Area3D and node.has_method("get_target"):
		target = node.get_target()

	if target == null:
		return false

	return target == self or target.is_ancestor_of(self)
