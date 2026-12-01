class_name InteractionZone
extends Area3D

# ==================================================
# INTERACTION ZONE
#
# One place in the level where the player can do
# something. Detection mirrors DetectionArea.gd: a
# collision shape sized to the interaction radius, a
# mask that only sees the player (layer 2), and
# enter/exit hooked to the PlayerInteractor through a
# group so this node never needs a path into the
# player scene.
#
# The Area3D shape decides where the prompt first
# appears. Interactable.interaction_range then trims
# the far edge of large shapes, so a big trigger
# volume doesn't let you interact from across it.
#
# Availability (cooldown, one_time) is per-instance
# even though `interactable` is a shared resource —
# two wells placed from one resource must not share a
# cooldown. Same reasoning as EquipmentData instances.
#
# Subclasses override _execute() to do the actual
# thing: give an item, open dialogue, rest at a well.
# ==================================================

signal interacted(interactor: Node)
signal availability_changed(available: bool)

## What this offers. Can be a shared .tres resource.
@export var interactable: Interactable

## Uncheck to keep the zone but stop offering a prompt.
@export var show_prompt: bool = true

## Optional marker the player is walked to before the interaction runs.
## With a stand spot, the interaction plays out where the artist put it
## rather than wherever the player happened to press the key. Leave empty
## for interactions that should fire in place (examining, picking up).
@export var stand_spot_path: NodePath

var _cooldown_timer: float = 0.0
var _used: bool = false
var _interactor: Node = null


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _process(delta: float) -> void:
	if _cooldown_timer <= 0.0:
		return
	_cooldown_timer = maxf(0.0, _cooldown_timer - delta)
	if _cooldown_timer <= 0.0:
		availability_changed.emit(is_available())


func _exit_tree() -> void:
	# body_exited is not guaranteed when the zone is freed.
	_release_interactor()


# ---------- State ----------

## The prompt may show this zone.
func is_targetable() -> bool:
	return (
		show_prompt
		and interactable != null
		and not (interactable.one_time and _used)
	)


## The interact key may fire this zone right now.
func is_available() -> bool:
	if not is_targetable():
		return false
	if not interactable.enabled:
		return false
	return _cooldown_timer <= 0.0


func get_prompt_text() -> String:
	if interactable == null:
		return ""
	return interactable.prompt_text


func get_prompt_type() -> int:
	if interactable == null:
		return Interactable.Type.EXAMINE
	return interactable.type


func is_holding_required() -> bool:
	return interactable != null and interactable.hold_duration > 0.0


## Where the player should stand to perform this interaction, or null
## if the interaction fires wherever the player already is.
func get_stand_spot() -> Node3D:
	if stand_spot_path.is_empty():
		return null
	return get_node_or_null(stand_spot_path) as Node3D


# ---------- Trigger ----------

## Called by PlayerInteractor when the interact key fires.
## Returns true only if the interaction actually went through.
func try_interact(interactor: Node) -> bool:
	if not is_available():
		return false

	_execute(interactor)

	if interactable.cooldown > 0.0:
		_cooldown_timer = interactable.cooldown
	if interactable.one_time:
		_used = true

	availability_changed.emit(is_available())
	interacted.emit(interactor)
	return true


## Override in subclasses: what this zone actually does.
## Runs before cooldown / one_time are applied, so it can
## read state that is about to be consumed.
func _execute(_interactor: Node) -> void:
	pass


# ---------- Registration ----------

func _on_body_entered(body: Node3D) -> void:
	if not body.is_in_group(&"player"):
		return

	var interactor := _find_interactor()
	if interactor == null:
		return

	_interactor = interactor
	interactor.call(&"register_zone", self)


func _on_body_exited(body: Node3D) -> void:
	if not body.is_in_group(&"player"):
		return
	_release_interactor()


func _find_interactor() -> Node:
	var tree := get_tree()
	if tree == null:
		return null
	# Group lookup instead of a NodePath: the zones live in map
	# scenes and must not care where PlayerInteractor sits inside
	# player.tscn.
	return tree.get_first_node_in_group(&"player_interactor")


func _release_interactor() -> void:
	if _interactor == null:
		return
	if is_instance_valid(_interactor):
		_interactor.call(&"unregister_zone", self)
	_interactor = null
