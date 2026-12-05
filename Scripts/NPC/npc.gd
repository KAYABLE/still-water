class_name NPC
extends Node3D

# ==================================================
# NPC
#
# A character sitting in the world. On interaction it
# stands up, turns to the player, and opens the UI its
# kind asks for:
#
# - MERCHANT: stock list with prices in pearls;
# - STORY: a visual-novel dialogue box (E advances).
#
# When the UI closes the NPC sits back down and hands
# control back to the player. The sitting clips come
# from the same DS1 library the player uses, so an NPC
# is just the player model with a different driver.
#
# The InteractionZone child owns detection and the
# prompt; this script only reacts to `interacted`.
# ==================================================

enum Kind {
	STORY,
	MERCHANT,
}

const DIALOGUE_GROUP: StringName = &"dialogue_box"
const MERCHANT_GROUP: StringName = &"merchant_menu"

# Shared clips from the DS1 library (no bank folder).
const SIT_IDLE_CLIP: StringName = &"Sitting_Idle"
const SIT_DOWN_CLIP: StringName = &"Sitting_Enter"
const STAND_UP_CLIP: StringName = &"Sitting_Exit"

@export_group("Identity")
@export var display_name: String = "Traveler"
@export var kind: Kind = Kind.STORY

@export_group("Story")
## Optional shared conversation asset. When set it wins over the inline
## dialogue_lines below, so one asset can drive many NPCs.
@export var dialogue: DialogueData

## One entry per dialogue page. Advanced with the interact key.
@export var dialogue_lines: Array[String] = []

@export_group("Merchant")
## What this merchant sells. Empty means the menu opens with no stock.
@export var stock: Array[MerchantOffer] = []
## Show the blacksmith services in the merchant menu (reinforce and
## upgrade weapon). Leave off for ordinary traders.
@export var is_blacksmith: bool = false

@export_group("Quest")
## Optional quest this NPC offers or turns in (authored with the
## Still Water Workshop dock).
@export var quest: QuestData
## Start the quest when the conversation ends. Has no effect once the
## quest is active or already completed.
@export var gives_quest_on_talk: bool = false
## Complete the quest when the conversation ends, if it is active.
@export var completes_quest_on_talk: bool = false

@export_group("Animation")
@export var animation_player_path: NodePath = ^"Model/UAL1_Standard/AnimationPlayer"
@export var animation_tree_path: NodePath = ^"Model/UAL1_Standard/AnimationTree"

@onready var zone: InteractionZone = $InteractionZone
## Optional combat half (see hostility.gd). A friendly NPC without the
## node still works exactly as before.
@onready var hostility: Node = get_node_or_null(^"Hostility")

## Mirrored by NPCHostility so lock-on can see this NPC as a target
## once it turns hostile.
var health: float = 1.0

var _player: AnimationPlayer = null
var _tree: AnimationTree = null
var _interactor: Node = null

## True from the moment the interaction starts until the NPC is
## seated again, so a second press cannot start a parallel sequence.
var _busy: bool = false

## The NPC starts the scene seated.
var _seated: bool = true


func _ready() -> void:
	add_to_group(&"npc")

	if hostility != null:
		health = float(hostility.get("max_health"))
		if hostility.has_signal(&"health_changed"):
			hostility.connect(&"health_changed", _on_hostility_health_changed)

	_player = get_node_or_null(animation_player_path) as AnimationPlayer
	_tree = get_node_or_null(animation_tree_path) as AnimationTree

	# The model scene carries the player's locomotion tree. This NPC is
	# driven straight from the AnimationPlayer, so the tree must not
	# fight the sit clips.
	if _tree != null:
		_tree.active = false

	if zone != null:
		zone.interacted.connect(_on_interacted)

	_play_looping(SIT_IDLE_CLIP)


## True while the NPC can still be talked to / traded with.
func is_alive() -> bool:
	return health > 0.0


func _on_hostility_health_changed(current: float, _maximum: float) -> void:
	health = current


# ---------- Interaction ----------

func _on_interacted(interactor: Node) -> void:
	if _busy or interactor == null:
		return

	# A provoked NPC is a fight, not a conversation.
	if hostility != null and hostility.has_method(&"is_hostile") and hostility.call(&"is_hostile"):
		return

	_busy = true
	_interactor = interactor
	var body := _player_body()
	if body != null:
		_face(body.global_position)
	_set_interactor_busy(true)
	_lock_control(true)

	await _stand_up()

	if kind == Kind.MERCHANT:
		await _open_merchant()
	else:
		await _open_dialogue()

	# Hand control back the moment the menu or the last page closes; the
	# NPC sitting down is scenery the player can walk away from.
	_lock_control(false)
	_set_interactor_busy(false)

	await _sit_down()

	_interactor = null
	_busy = false


func _open_dialogue() -> void:
	var lines := _lines()
	if lines.is_empty():
		return

	var box := get_tree().get_first_node_in_group(DIALOGUE_GROUP)
	if box == null or not box.has_method("open"):
		push_warning("NPC '%s': no dialogue box in group '%s'." % [display_name, DIALOGUE_GROUP])
		return

	var speaker := display_name
	if dialogue != null and not dialogue.speaker.strip_edges().is_empty():
		speaker = dialogue.speaker

	box.call("open", speaker, lines)
	if box.has_signal(&"closed"):
		await box.closed

	_handle_quest_after_dialogue()


func _open_merchant() -> void:
	var menu := get_tree().get_first_node_in_group(MERCHANT_GROUP)
	if menu == null or not menu.has_method("open"):
		push_warning("NPC '%s': no merchant menu in group '%s'." % [display_name, MERCHANT_GROUP])
		return

	menu.call("open", display_name, stock, _inventory(), is_blacksmith, _lines())
	if menu.has_signal(&"closed"):
		await menu.closed


func _lines() -> Array[String]:
	if dialogue != null:
		return dialogue.to_lines()

	var lines: Array[String] = []
	for line in dialogue_lines:
		if not line.strip_edges().is_empty():
			lines.append(line)
	return lines


## Quest turn-in / handout runs after the box closes, so the text can
## announce it before the reward or objective changes under the player.
func _handle_quest_after_dialogue() -> void:
	if quest == null:
		return

	if completes_quest_on_talk and QuestLog.is_active(quest):
		QuestLog.complete(quest)
	elif gives_quest_on_talk:
		QuestLog.start(quest)


## `interactor` is the PlayerInteractor node; the character body and
## its Inventory live on the parent (the player scene root).
func _player_body() -> Node3D:
	if _interactor == null or not is_instance_valid(_interactor):
		return null
	return _interactor.get_parent() as Node3D


func _inventory() -> Node:
	var body := _player_body()
	if body == null:
		return null
	return body.get_node_or_null(^"Inventory")


func _set_interactor_busy(value: bool) -> void:
	if _interactor != null and is_instance_valid(_interactor):
		_interactor.set(&"busy", value)


func _lock_control(locked: bool) -> void:
	var body := _player_body()
	if body != null and body.has_method("set_control_locked"):
		body.call("set_control_locked", locked)


## Turn the whole NPC toward a world point. The model's own facing is
## baked into the skeleton, so rotating the root is enough.
func _face(point: Vector3) -> void:
	var to_point := point - global_position
	to_point.y = 0.0
	if to_point.length_squared() < 0.0001:
		return
	rotation.y = atan2(-to_point.x, -to_point.z)


# ---------- Sitting ----------

func _stand_up() -> void:
	if not _seated:
		return
	_seated = false
	await _play_once(STAND_UP_CLIP)


func _sit_down() -> void:
	if _seated:
		return
	_seated = true
	await _play_once(SIT_DOWN_CLIP)
	_play_looping(SIT_IDLE_CLIP)


func _play_once(short_name: StringName) -> void:
	if _player == null:
		return
	var clip := _clip(short_name)
	if not _player.has_animation(clip):
		return
	_player.play(clip)
	_player.seek(0.0, true)
	await get_tree().create_timer(_player.get_animation(clip).length).timeout


func _play_looping(short_name: StringName) -> void:
	if _player == null:
		return
	var clip := _clip(short_name)
	if not _player.has_animation(clip):
		return
	_player.play(clip)


## Full library name for a sitting clip.
func _clip(short_name: StringName) -> StringName:
	return StringName("%s/%s" % [WeaponAnimationStyle.CLIP_LIBRARY, short_name])
