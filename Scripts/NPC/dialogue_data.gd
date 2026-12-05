class_name DialogueData
extends Resource

# ==================================================
# DIALOGUE DATA
#
# A reusable conversation for one NPC: who is speaking
# and the pages, in order. Attach it to NPC.dialogue to
# override the inline dialogue_lines array.
#
# The Still Water Workshop dock can author these, and
# one asset can be shared by several NPC instances (for
# example every generic "Soldier" in a level).
# ==================================================

## Empty means the NPC's display_name is used.
@export var speaker: String = ""

## One page per entry; the dialogue box typewrites each and the
## interact key advances. Blank lines are skipped by the NPC.
@export_multiline var lines: PackedStringArray = PackedStringArray()


func to_lines() -> Array[String]:
	var out: Array[String] = []
	for line in lines:
		if not line.strip_edges().is_empty():
			out.append(line)
	return out
