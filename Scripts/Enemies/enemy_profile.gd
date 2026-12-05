class_name EnemyProfile
extends Resource

# ==================================================
# ENEMY PROFILE
#
# One authored stat block for an enemy: how tough it is,
# how hard it hits, what tier of pearls it drops, what
# it holds (weapon scene) and what it leaves behind
# (drops).
#
# Assign it to Enemy.profile. The Enemy copies these
# values over its own exports in _ready(), so two
# instances of the same scene can be a common soldier
# and a named knight without duplicating scenes.
#
# Created from the Still Water Workshop dock
# (Project > Tools > Workshop > Enemy).
# ==================================================

@export var display_name: String = ""

@export_group("Strength")
@export var max_health: float = 100.0
@export var attack_damage: float = 15.0
@export var attack_range: float = 2.5
@export var chase_speed: float = 3.5

## 0 Common, 1 Elite, 2 Named, 3 Boss. Drives the pearl tier.
@export_enum("Common", "Elite", "Named", "Boss") var rank: int = 0

@export_group("Rewards")
## Pearls on death. Negative uses the rank's default table.
@export var pearl_reward: int = -1

@export_group("Held")
## Optional weapon scene (e.g. a Test_Sword.tscn) spawned into the
## enemy's right hand, replacing the default weapon.
@export var weapon_scene: PackedScene

## Items dropped as world pickups on death. ItemData / EquipmentData
## resources, one pickup each.
@export var drops: Array[Resource] = []
