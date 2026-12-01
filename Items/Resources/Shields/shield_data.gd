class_name ShieldData
extends EquipmentData

@export var stability: float = 40.0
@export_range(0.0, 1.0) var physical_block: float = 0.85
@export var can_parry: bool = true
## DS1 wepMotionCategory: 48 Shield, 47 Greatshield.
@export var wepmotion_category: int = 48
