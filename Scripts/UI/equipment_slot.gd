extends PanelContainer

# ==================================================
# EQUIPMENT SLOT
#
# One card in the equipment menu: a slot name
# ("Right Hand 1", "Spell 2", "Item 4"), the item icon,
# its display name and a type/count line. Built by
# InventoryMenu for the hand, magic and item banks.
#
# Active quick slots (the ones the wheel currently
# points at) get a gold border so the menu mirrors the
# HUD. Empty slots stay visible so the shape of the
# loadout reads at a glance, and clicking any card
# emits `pressed` so the menu can open its item picker.
# ==================================================

signal pressed

@onready var slot_label: Label = $VBox/SlotLabel
@onready var icon_rect: TextureRect = $VBox/Icon
@onready var name_label: Label = $VBox/NameLabel
@onready var sub_label: Label = $VBox/SubLabel


func _ready() -> void:
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))


func setup(
	p_slot_name: String,
	p_item: Resource,
	p_sub: String,
	p_active: bool = false,
	p_fallback_name: String = ""
) -> void:
	slot_label.text = p_slot_name

	var texture: Texture2D = null
	var display_name := ""
	# Duck-typed: SpellData carries icon/display_name but isn't ItemData.
	if p_item != null:
		if "icon" in p_item:
			texture = p_item.get("icon") as Texture2D
		if "display_name" in p_item:
			display_name = str(p_item.get("display_name"))
	icon_rect.texture = texture
	name_label.text = display_name if display_name != "" else (p_fallback_name if p_fallback_name != "" else "—")
	sub_label.text = p_sub

	if p_active:
		add_theme_stylebox_override("panel", UIStyle.panel_stylebox(UIStyle.PANEL_RAISED, UIStyle.GOLD))
	else:
		remove_theme_stylebox_override("panel")


func _gui_input(event: InputEvent) -> void:
	if (
		event is InputEventMouseButton
		and event.pressed
		and event.button_index == MOUSE_BUTTON_LEFT
	):
		accept_event()
		pressed.emit()


func _on_hover(entered: bool) -> void:
	self_modulate = Color(1.25, 1.25, 1.3) if entered else Color.WHITE
