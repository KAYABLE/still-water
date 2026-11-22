class_name SpellData
extends Resource

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var icon: Texture2D
@export var fp_cost: float = 15.0
@export var stamina_cost: float = 10.0
@export var spell_scene: PackedScene
