extends PanelContainer

# ==================================================
# ITEM CELL
#
# One tile in the inventory grid: icon, name, stack
# count. The menu instantiates these into its grid,
# calls setup() right after adding, and listens to
# pressed. Children ignore the mouse so a click
# anywhere on the tile reaches this panel.
# ==================================================

signal pressed(item: Resource)

@onready var icon_rect: TextureRect = $VBox/Icon
@onready var name_label: Label = $VBox/NameLabel
@onready var count_label: Label = $VBox/CountLabel

var item: Resource = null


func _ready() -> void:
	# Subtle hover lift; cells hold no per-item style.
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))


func setup(p_item: Resource, p_count: int) -> void:
	item = p_item
	# Duck-typed: SpellData doesn't extend ItemData, so consumers
	# read the shared fields off whatever resource they get.
	if item != null and "icon" in item:
		icon_rect.texture = item.get("icon") as Texture2D
	if item != null and "display_name" in item:
		name_label.text = str(item.get("display_name"))
	count_label.text = "" if p_count <= 1 else str(p_count)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		pressed.emit(item)


func _on_hover(entered: bool) -> void:
	self_modulate = Color(1.25, 1.25, 1.3) if entered else Color.WHITE
