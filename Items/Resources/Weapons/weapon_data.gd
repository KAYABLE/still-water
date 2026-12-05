class_name WeaponData
extends EquipmentData

@export var damage: float = 25.0
@export var stamina_cost: float = 15.0
@export var moveset_id: StringName = &"straight_sword"
## DS1 wepMotionCategory: picks the attack bank (23 straight sword,
## 30 axe, 25 greatsword, ...). See WeaponAnimationStyle.PRESETS.
@export var wepmotion_category: int = 23

@export_group("Smithing")
## Blacksmith reinforce level, +1 to +10.
@export_range(0, 10) var reinforce_level: int = 0
## Blacksmith special upgrade rank, 0 to 3.
@export_range(0, 3) var upgrade_level: int = 0


## Damage scale applied on top of `damage` by the combat controller.
func damage_multiplier() -> float:
	return 1.0 + 0.08 * float(reinforce_level) + 0.15 * float(upgrade_level)
