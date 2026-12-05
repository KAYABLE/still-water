
extends Node

signal stamina_changed(current: float, maximum: float)

@export var max_stamina: float = 120.0
@export var regen_rate: float = 20.0
@export var regen_delay: float = 0.8

var stamina: float
var regen_timer: float = 0.0

func _ready() -> void:
	stamina = max_stamina
	stamina_changed.emit(stamina, max_stamina)


func _process(delta: float) -> void:
	if regen_timer > 0.0:
		regen_timer = maxf(0.0, regen_timer - delta)
		return

	if stamina < max_stamina:
		stamina = minf(
			stamina + regen_rate * delta,
			max_stamina
		)
		stamina_changed.emit(stamina, max_stamina)


func spend(amount: float) -> bool:
	if amount <= 0.0:
		return true

	if stamina <= 0.0:
		return false

	stamina = maxf(0.0, stamina - amount)
	regen_timer = regen_delay
	stamina_changed.emit(stamina, max_stamina)
	return stamina > 0.0


func restore(amount: float) -> void:
	if amount <= 0.0:
		return

	stamina = minf(stamina + amount, max_stamina)
	stamina_changed.emit(stamina, max_stamina)


## Exact value, used when loading a save.
func restore_to(value: float) -> void:
	stamina = clampf(value, 0.0, max_stamina)
	regen_timer = 0.0
	stamina_changed.emit(stamina, max_stamina)
