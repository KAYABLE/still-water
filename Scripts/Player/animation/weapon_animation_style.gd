class_name WeaponAnimationStyle
extends Resource

# ==================================================
# WEAPON ANIMATION STYLE
#
# Describes one DS1 weapon style as animation data, not
# as a hand-built AnimationTree. The player's tree is
# generated from this resource at runtime, so every
# weapon class gets its own stance, locomotion and
# attack clips by changing one value.
#
# DS1 animation layout (Souls Modding "Attack Animation
# Schema" + "WepmotionCategory List"):
#
#   AnimID = category * 10000 + hand + action
#   hand   3000 = right hand, 4000 = both hands, 5000 = left hand
#   action  000 quick A, 001 quick B, 002 quick A (repeat)
#           300 strong A, 301 strong after quick, 310 strong B
#           500 running attack, 600/640 jumping attack
#           900 quick attack after a dodge
#
# Passive banks (a00, a02, a03, a10, a12, a13, a14,
# a15, a16) hold the idle / walk / jog / run / block
# sets that go with the right hand's weapon.
# ==================================================

const CLIP_LIBRARY := "UAL1_Standard_DS1_FixedFingers"
const CLIP_FOLDER := "DS1|c0000|"

# Hands (offsets inside an attack bank).
const HAND_RIGHT := 3000
const HAND_BOTH := 4000
const HAND_LEFT := 5000

# Attack actions.
const ACTION_QUICK_A := 0
const ACTION_QUICK_B := 1
const ACTION_QUICK_REPEAT := 2
const ACTION_STRONG_A := 300
const ACTION_STRONG_AFTER_QUICK := 301
const ACTION_STRONG_B := 310
const ACTION_RUNNING := 500
const ACTION_JUMPING := 600
const ACTION_JUMPING_ALT := 640
const ACTION_AFTER_DODGE := 900
const ACTION_KICK := 100

# Passive (stance) animation ids inside the passive bank.
const STANCE_IDLE := 0
const STANCE_BLOCK := 1
const STANCE_BLOCK_GREATSHIELD := 3
const STANCE_WALK_BASE := 200        # 200..207 = forward,back,left,right,4 diagonals
const STANCE_JOG := 500
const STANCE_RUN := 510

# Passive bank used when a shield itself is two-handed.
const TWO_HANDED_SHIELD_PASSIVE := 15

## wepMotionCategory of this weapon: drives the attack bank.
@export var category: int = 23
@export var display_name: String = "Straight Sword"

## wepMotionOneHandedId / wepMotionTwoHandedId.
@export var one_handed_passive: int = 0
@export var two_handed_passive: int = 10

## True for shield / greatshield categories: block and parry are native.
@export var is_shield: bool = false

# Every attack category from the DS1 wepmotion list, with the
# passive stance that goes with it. Editing this table is the
# single place to add or retune a weapon style.
const PRESETS: Dictionary = {
	20: {"name": "Dagger", "one_handed": 0, "two_handed": 10, "shield": false},
	23: {"name": "Straight Sword", "one_handed": 0, "two_handed": 10, "shield": false},
	25: {"name": "Greatsword", "one_handed": 2, "two_handed": 12, "shield": false},
	26: {"name": "Ultra Greatsword", "one_handed": 2, "two_handed": 12, "shield": false},
	27: {"name": "Rapier", "one_handed": 0, "two_handed": 10, "shield": false},
	28: {"name": "Curved Sword", "one_handed": 0, "two_handed": 10, "shield": false},
	29: {"name": "Katana", "one_handed": 0, "two_handed": 10, "shield": false},
	30: {"name": "Axe", "one_handed": 2, "two_handed": 12, "shield": false},
	32: {"name": "Greataxe", "one_handed": 2, "two_handed": 12, "shield": false},
	33: {"name": "Hammer", "one_handed": 2, "two_handed": 12, "shield": false},
	35: {"name": "Great Hammer", "one_handed": 2, "two_handed": 12, "shield": false},
	36: {"name": "Spear", "one_handed": 3, "two_handed": 13, "shield": false},
	38: {"name": "Halberd", "one_handed": 3, "two_handed": 13, "shield": false},
	41: {"name": "Spell Tool", "one_handed": 0, "two_handed": 10, "shield": false},
	42: {"name": "Fists", "one_handed": 0, "two_handed": 10, "shield": false},
	43: {"name": "Whip", "one_handed": 2, "two_handed": 10, "shield": false},
	44: {"name": "Bow", "one_handed": 0, "two_handed": 14, "shield": false},
	46: {"name": "Crossbow", "one_handed": 0, "two_handed": 16, "shield": false},
	47: {"name": "Greatshield", "one_handed": 2, "two_handed": 15, "shield": true},
	48: {"name": "Shield", "one_handed": 2, "two_handed": 15, "shield": true},
}


## Builds the style for a DS1 wepmotion category (23 = straight
## sword, 30 = axe, 48 = shield, ...). Unknown categories fall back
## to the straight-sword layout instead of producing a broken tree.
static func for_category(wepmotion_category: int) -> WeaponAnimationStyle:
	var style := WeaponAnimationStyle.new()
	style.category = wepmotion_category
	if PRESETS.has(wepmotion_category):
		var preset: Dictionary = PRESETS[wepmotion_category]
		style.display_name = preset["name"]
		style.one_handed_passive = preset["one_handed"]
		style.two_handed_passive = preset["two_handed"]
		style.is_shield = preset["shield"]
	else:
		style.display_name = "Weapon %d" % wepmotion_category
	return style


## Full AnimationPlayer name for one DS1 clip, e.g.
## "UAL1_Standard_DS1_FixedFingers/DS1|c0000|a23_3000".
func clip(bank: int, anim_id: int) -> StringName:
	return StringName("%s/%sa%02d_%04d" % [CLIP_LIBRARY, CLIP_FOLDER, bank, anim_id])


## Passive bank used for stance / locomotion / block in this hand.
func stance_bank(two_handed: bool) -> int:
	return two_handed_passive if two_handed else one_handed_passive


## Block pose bank. A shield held two-handed (or in the right hand)
## uses the dedicated a15 Two-Handed Shield set.
func block_bank(two_handed_shield: bool) -> int:
	return TWO_HANDED_SHIELD_PASSIVE if two_handed_shield else stance_bank(false)


func idle_clip(two_handed: bool) -> StringName:
	return clip(stance_bank(two_handed), STANCE_IDLE)


## direction: 0 forward, 1 back, 2 left, 3 right, 4 back-left,
## 5 back-right, 6 forward-left, 7 forward-right.
func walk_clip(direction: int, two_handed: bool) -> StringName:
	return clip(stance_bank(two_handed), STANCE_WALK_BASE + clampi(direction, 0, 7))


func jog_clip(two_handed: bool) -> StringName:
	return clip(stance_bank(two_handed), STANCE_JOG)


func run_clip(two_handed: bool) -> StringName:
	return clip(stance_bank(two_handed), STANCE_RUN)


func block_idle_clip(greatshield: bool, two_handed_shield: bool) -> StringName:
	var anim_id := STANCE_BLOCK_GREATSHIELD if greatshield else STANCE_BLOCK
	return clip(block_bank(two_handed_shield), anim_id)


func block_walk_clip(direction: int, two_handed_shield: bool) -> StringName:
	return clip(block_bank(two_handed_shield), STANCE_WALK_BASE + clampi(direction, 0, 7))


## 1H light combo: quick A -> quick B -> quick A.
func light_attack_clip(combo_index: int, two_handed: bool) -> StringName:
	var hand := HAND_BOTH if two_handed else HAND_RIGHT
	var actions: Array[int] = [
		ACTION_QUICK_A, ACTION_QUICK_B, ACTION_QUICK_REPEAT,
	]
	return clip(category, hand + actions[combo_index % actions.size()])


## 1H heavy combo: strong A -> strong after quick -> strong B.
func heavy_attack_clip(combo_index: int, two_handed: bool) -> StringName:
	var hand := HAND_BOTH if two_handed else HAND_RIGHT
	var actions: Array[int] = [
		ACTION_STRONG_A, ACTION_STRONG_AFTER_QUICK, ACTION_STRONG_B,
	]
	return clip(category, hand + actions[combo_index % actions.size()])


func running_attack_clip(two_handed: bool) -> StringName:
	var hand := HAND_BOTH if two_handed else HAND_RIGHT
	return clip(category, hand + ACTION_RUNNING)


func rolling_attack_clip(two_handed: bool) -> StringName:
	var hand := HAND_BOTH if two_handed else HAND_RIGHT
	return clip(category, hand + ACTION_AFTER_DODGE)


func jumping_attack_clip(two_handed: bool) -> StringName:
	var hand := HAND_BOTH if two_handed else HAND_RIGHT
	return clip(category, hand + ACTION_JUMPING)


func kick_clip(two_handed: bool) -> StringName:
	var hand := HAND_BOTH if two_handed else HAND_RIGHT
	return clip(category, hand + ACTION_KICK)


## Shield bash / shield attack uses the left-hand quick combo.
func shield_attack_clip(combo_index: int) -> StringName:
	return clip(category, HAND_LEFT + (combo_index % 3))
