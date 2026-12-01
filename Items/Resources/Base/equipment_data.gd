class_name EquipmentData
extends ItemData

@export var mesh_scene: PackedScene
# Optional explicit animation style. Weapons and shields that leave this
# null use the preset for their DS1 wepmotion category, so every class in
# the library animates without a hand-authored AnimationTree per weapon.
@export var animation_style: WeaponAnimationStyle = null
