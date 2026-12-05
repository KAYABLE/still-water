extends Node

# ==================================================
# QUEST LOG (autoload: QuestLog)
#
# The list of quests the player has taken and finished.
# Deliberately small: quests carry their own text and
# rewards, this node only decides what state they are
# in and pays on completion.
#
# Gameplay code starts and finishes quests:
#
#   QuestLog.start(some_quest)      # NPC accepted it
#   QuestLog.complete(some_quest)   # objective met
#   QuestLog.is_active(some_quest)
#
# A quest is identified by QuestData.key(), which is its
# id (or its resource path when no id was authored).
# ==================================================

signal quest_started(quest: QuestData)
signal quest_completed(quest: QuestData)
signal changed

## Active QuestData resources, in the order they were taken.
var _active: Array[QuestData] = []

## Keys of finished quests.
var _completed: Array[StringName] = []


func start(quest: QuestData) -> bool:
	if quest == null:
		return false
	if is_active(quest):
		return false
	if is_completed(quest) and not quest.repeatable:
		return false

	_active.append(quest)
	quest_started.emit(quest)
	changed.emit()
	return true


func complete(quest: QuestData) -> bool:
	if quest == null:
		return false
	if not is_active(quest):
		return false

	_active.erase(quest)
	var key: StringName = quest.key()
	if not _completed.has(key):
		_completed.append(key)

	_pay(quest.reward_pearls, quest.reward_items)
	quest_completed.emit(quest)
	changed.emit()
	return true


func is_active(quest: QuestData) -> bool:
	if quest == null:
		return false
	return _active.has(quest)


func is_completed(quest: QuestData) -> bool:
	if quest == null:
		return false
	return _completed.has(quest.key())


func active_quests() -> Array[QuestData]:
	return _active.duplicate()


func completed_keys() -> Array[StringName]:
	return _completed.duplicate()


## Called by the save system later; kept public so a load can rebuild
## the log without going through start()/complete().
func restore(active: Array[QuestData], completed: Array[StringName]) -> void:
	_active = active.duplicate()
	_completed = completed.duplicate()
	changed.emit()


func _pay(pearls: int, items: Array[Resource]) -> void:
	var player := get_tree().get_first_node_in_group(&"player")
	if player == null:
		return

	var inventory := player.get_node_or_null(^"Inventory")
	if inventory == null:
		return

	if pearls > 0 and inventory.has_method("add_pearls"):
		inventory.call("add_pearls", pearls)

	if not items.is_empty() and inventory.has_method("add_item"):
		for item in items:
			if item != null:
				inventory.call("add_item", item, 1)
