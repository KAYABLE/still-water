extends Node3D

# ==================================================
# ENEMY HEALTH BAR
#
# A billboard bar floating above an enemy's head: a red
# fill over a translucent dark backing, drawn by one
# quad and one shader (Shaders/enemy_health_bar.gdshader).
# No texture to import, and because the fill is cropped
# in UV space the bar stays correct when the enemy turns.
#
# Self-wiring, the same way the HUD resolves its health
# node: point enemy_path at whatever carries health (the
# default ".." is the parent) and this listens for its
# health_changed(current, maximum) signal. The enemy
# knows nothing about the bar, so any scene with that
# signal can carry one.
#
# Children ready before parents, so the enemy's own
# "full health" emit in _ready lands after we connect.
# ==================================================

@export var enemy_path: NodePath = ^".."

## How long the bar stays up after the enemy takes a hit.
@export var show_duration: float = 3.0

@onready var bar: MeshInstance3D = $Bar

var _enemy: Node = null
var _last_health: float = 0.0
var _has_baseline: bool = false
var _damage_timer: float = 0.0
var _targeted: bool = false


func _ready() -> void:
	# The material lives on the shared scene resource; duplicate it or
	# every enemy in the level would share one fill ratio.
	if bar.material_override != null:
		bar.material_override = bar.material_override.duplicate()

	_enemy = get_node_or_null(enemy_path)
	if _enemy == null:
		push_warning("EnemyHealthBar: no enemy at '%s'" % enemy_path)
	elif not _enemy.has_signal("health_changed"):
		push_warning(
			"EnemyHealthBar: '%s' has no health_changed signal" % _enemy
		)
	else:
		_enemy.connect("health_changed", set_health)

	# The bar only appears when this enemy was recently hit or is the
	# player's lock-on target; everything else keeps it hidden.
	_wire_lock_on()

	# Hidden until either condition happens (the enemy's own full-health
	# emit in _ready must not count as a hit — see set_health).
	visible = false


func _process(delta: float) -> void:
	if _damage_timer > 0.0:
		_damage_timer = maxf(_damage_timer - delta, 0.0)

	var should_show := _targeted or _damage_timer > 0.0
	if visible != should_show:
		visible = should_show
	if not visible:
		return

	# Keep the quad flat to the camera so it always reads as a clean,
	# screen-aligned rectangle. (This build's shader `billboard`
	# render mode fails to compile, so we billboard in code instead.)
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return

	# Copying the camera's basis is an exact billboard: the quad's
	# +Z ends up pointing from the bar back at the camera, and its
	# X/Y land on the screen's horizontal/vertical, so the fill's
	# left edge always lands on screen-left.
	var transform := bar.global_transform
	transform.basis = camera.global_transform.basis
	bar.global_transform = transform


## Pushes a health ratio into the shader. The quad keeps its left edge
## pinned and drains toward the right.
func set_health(current: float, maximum: float) -> void:
	var ratio := clampf(current / maximum, 0.0, 1.0) if maximum > 0.0 else 0.0
	var material := bar.material_override as ShaderMaterial
	if material != null:
		material.set_shader_parameter("fill_ratio", ratio)

	# Only a decrease counts as a hit. The first emit (full health, from
	# the enemy's _ready) just establishes the baseline so spawning an
	# enemy never flashes the bar.
	if _has_baseline and current < _last_health - 0.001:
		_damage_timer = show_duration
	_last_health = current
	_has_baseline = true


## Listens to the player's LockOn node: while this enemy is the lock
## target the bar stays up, regardless of damage.
func _wire_lock_on() -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		return
	var lock := player.get_node_or_null(^"LockOn")
	if lock == null or not lock.has_signal("lock_on_changed"):
		push_warning("EnemyHealthBar: no LockOn node with lock_on_changed")
		return
	lock.connect("lock_on_changed", _on_lock_changed)
	if lock.has_method("get_target"):
		_targeted = lock.call("get_target") == _enemy


func _on_lock_changed(target: Node) -> void:
	_targeted = target == _enemy
