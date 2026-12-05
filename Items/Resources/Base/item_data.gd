class_name ItemData
extends Resource

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var icon: Texture2D
## Base worth in pearls. Merchants buy items back for a fraction of it.
@export var value: int = 25
