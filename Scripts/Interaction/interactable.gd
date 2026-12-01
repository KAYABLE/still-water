class_name Interactable
extends Resource

# ==================================================
# INTERACTABLE
#
# Pure data for one interaction: what the prompt
# says, how far away it works, whether it can be
# repeated.
#
# Deliberately holds no runtime state — cooldowns
# and one-time-use flags live on InteractionZone
# instead, so a single resource can back many
# level placements. Same split as ItemData /
# EquipmentData versus the nodes that use them.
# ==================================================

enum Type {
	EXAMINE,
	TALK,
	WELL,
	PICKUP,
	CUSTOM,
}

## Text shown next to the key icon in the prompt.
@export var prompt_text: String = "Interact"

## Kind of interaction. Cosmetic for now; systems can
## branch on it later (dialogue, rest menu, loot)
## without touching the zone.
@export var type: Type = Type.EXAMINE

## Furthest distance — player origin to zone origin —
## at which this fires. The Area3D shape decides where
## the prompt first appears; this trims the far edge
## of large shapes.
@export var interaction_range: float = 2.5

## Seconds the key must be held. 0 = one press fires it.
@export var hold_duration: float = 0.0

## Seconds after use before it can fire again. 0 = none.
@export var cooldown: float = 0.0

## If true, can only ever be used once.
@export var one_time: bool = false

## Uncheck to disable without deleting the zone from the scene.
@export var enabled: bool = true
