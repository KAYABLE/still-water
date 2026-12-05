class_name QuestData
extends Resource

# ==================================================
# QUEST DATA
#
# One authored quest: an id, the text the player sees,
# the objectives a designer is tracking by hand (or by
# a future event), and the purse/items paid on turn-in.
#
# Create these from the Still Water Workshop dock
# (Project > Tools) or by right-clicking in the
# FileSystem dock: Create New > Resource > QuestData.
# ==================================================

## Stable key used by saves and by dialogue/quest hooks. Not the title.
@export var id: StringName = &""

@export var title: String = ""
@export_multiline var summary: String = ""

## One line per objective, shown in the future quest log UI.
@export var objectives: PackedStringArray = PackedStringArray()

@export_group("Rewards")
@export var reward_pearls: int = 0
## Items (ItemData / EquipmentData / ...) handed over on completion.
@export var reward_items: Array[Resource] = []

@export_group("Rules")
## Allow the quest to start again after completion.
@export var repeatable: bool = false


func key() -> StringName:
	return id if id != &"" else StringName(resource_path)
