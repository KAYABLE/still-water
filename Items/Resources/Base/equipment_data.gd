class_name EquipmentData
extends ItemData

@export var mesh_scene: PackedScene
# Right-hand weapons point at their own AnimationNodeBlendTree; the visual
# controller swaps AnimationTree.tree_root to it on a slot change. Shields
# leave this null and keep sharing the player's default set.
@export var animation_set: AnimationNodeBlendTree = null
