
extends Node

signal health_changed(current: float, maximum: float)
signal player_died

@export var max_health: float = 100.0
var health: float


func _ready() -> void:
	health = max_health
	health_changed.emit(health, max_health)


func take_damage(amount: float) -> void:
	if health <= 0.0 or amount <= 0.0:
		return

	health = clampf(health - amount, 0.0, max_health)
	health_changed.emit(health, max_health)

	print("HP: ", health, "/", max_health)

	if health <= 0.0:
		player_died.emit()


func heal(amount: float) -> void:
	if health <= 0.0 or amount <= 0.0:
		return

	health = clampf(health + amount, 0.0, max_health)
	health_changed.emit(health, max_health)


## Exact value, used when loading a save (heal() is intentionally a
## no-op on a zero-health body).
func restore(value: float) -> void:
	health = clampf(value, 0.0, max_health)
	health_changed.emit(health, max_health)
