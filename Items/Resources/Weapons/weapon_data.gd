class_name WeaponData
extends EquipmentData

@export var damage: float = 25.0
@export var stamina_cost: float = 15.0
@export var moveset_id: StringName = &"straight_sword"
## DS1 wepMotionCategory: picks the attack bank (23 straight sword,
## 30 axe, 25 greatsword, ...). See WeaponAnimationStyle.PRESETS.
@export var wepmotion_category: int = 23
