extends CanvasLayer

# ==================================================
# MERCHANT MENU
#
# Opened by a merchant NPC once it has stood up. The
# root view is the service list:
#
#   Buy               the merchant's stock
#   Sell              the player's items, at half value
#   Reinforce weapon  blacksmiths only, +1 to +10
#   Upgrade weapon    blacksmiths only, rank 0 to 3
#   Talk              the merchant's dialogue pages
#   Leave             sit back down
#
# Reinforce and upgrade live on the equipped WeaponData
# (see WeaponData.damage_multiplier), so a smith's work
# follows the weapon into combat.
#
# Runs at PROCESS_MODE_ALWAYS and pauses the tree while
# open, same contract as InventoryMenu / RestMenu. The
# NPC listens on `closed` to sit back down.
# ==================================================

signal closed

enum View {
	MENU,
	BUY,
	SELL,
	SMITH,
	TALK,
}

const REINFORCE_MAX: int = 10
const UPGRADE_MAX: int = 3
## Cost of the next level = base * (current level + 1).
const REINFORCE_BASE_COST: int = 120
const UPGRADE_BASE_COST: int = 400
## Merchants buy items back for this fraction of ItemData.value.
const SELL_RATE: float = 0.5

@onready var title_label: Label = $Root/Frame/Margin/VBox/Title
@onready var pearls_label: Label = $Root/Frame/Margin/VBox/Pearls

@onready var menu_view: VBoxContainer = $Root/Frame/Margin/VBox/Content/MenuView
@onready var buy_view: VBoxContainer = $Root/Frame/Margin/VBox/Content/BuyView
@onready var sell_view: VBoxContainer = $Root/Frame/Margin/VBox/Content/SellView
@onready var smith_view: VBoxContainer = $Root/Frame/Margin/VBox/Content/SmithView
@onready var talk_view: VBoxContainer = $Root/Frame/Margin/VBox/Content/TalkView

@onready var buy_button: Button = $Root/Frame/Margin/VBox/Content/MenuView/BuyButton
@onready var sell_button: Button = $Root/Frame/Margin/VBox/Content/MenuView/SellButton
@onready var reinforce_button: Button = $Root/Frame/Margin/VBox/Content/MenuView/ReinforceButton
@onready var upgrade_button: Button = $Root/Frame/Margin/VBox/Content/MenuView/UpgradeButton
@onready var talk_button: Button = $Root/Frame/Margin/VBox/Content/MenuView/TalkButton
@onready var leave_button: Button = $Root/Frame/Margin/VBox/Content/MenuView/LeaveButton

@onready var buy_rows: VBoxContainer = $Root/Frame/Margin/VBox/Content/BuyView/Scroll/Rows
@onready var sell_rows: VBoxContainer = $Root/Frame/Margin/VBox/Content/SellView/Scroll/Rows
@onready var smith_rows: VBoxContainer = $Root/Frame/Margin/VBox/Content/SmithView/Scroll/Rows
@onready var smith_title: Label = $Root/Frame/Margin/VBox/Content/SmithView/SmithTitle
@onready var talk_speaker: Label = $Root/Frame/Margin/VBox/Content/TalkView/Speaker
@onready var talk_text: Label = $Root/Frame/Margin/VBox/Content/TalkView/Scroll/Text
@onready var talk_next: Button = $Root/Frame/Margin/VBox/Content/TalkView/NextButton

@onready var buy_back: Button = $Root/Frame/Margin/VBox/Content/BuyView/BackButton
@onready var sell_back: Button = $Root/Frame/Margin/VBox/Content/SellView/BackButton
@onready var smith_back: Button = $Root/Frame/Margin/VBox/Content/SmithView/BackButton
@onready var talk_back: Button = $Root/Frame/Margin/VBox/Content/TalkView/BackButton

var _open: bool = false
var _view: View = View.MENU
var _merchant_name: String = "Merchant"
var _offers: Array = []
var _sold: Array[bool] = []
var _inventory: Node = null
var _equipment: Node = null
var _blacksmith: bool = false
var _smith_mode: StringName = &"reinforce"
var _talk_lines: Array[String] = []
var _talk_index: int = 0


func _ready() -> void:
	visible = false
	add_to_group(&"merchant_menu")

	buy_button.pressed.connect(_show.bind(View.BUY))
	sell_button.pressed.connect(_show.bind(View.SELL))
	reinforce_button.pressed.connect(_open_smith.bind(&"reinforce"))
	upgrade_button.pressed.connect(_open_smith.bind(&"upgrade"))
	talk_button.pressed.connect(_open_talk)
	leave_button.pressed.connect(close)

	buy_back.pressed.connect(_show.bind(View.MENU))
	sell_back.pressed.connect(_show.bind(View.MENU))
	smith_back.pressed.connect(_show.bind(View.MENU))
	talk_back.pressed.connect(_show.bind(View.MENU))
	talk_next.pressed.connect(_on_talk_next)


func _input(event: InputEvent) -> void:
	if not _open:
		return
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		if _view != View.MENU:
			_show(View.MENU)
		else:
			close()


## `offers` is an Array[MerchantOffer]; `inventory` is the player's
## Inventory node (it owns pearls and the item stacks). `talk_lines` are
## the dialogue pages the Talk service reads.
func open(
	merchant_name: String,
	offers: Array,
	inventory: Node,
	blacksmith: bool = false,
	talk_lines: Array = []
) -> void:
	if _open:
		return

	_open = true
	_merchant_name = merchant_name
	_offers = offers.duplicate()
	_sold.clear()
	_sold.resize(_offers.size())
	_sold.fill(false)
	_inventory = inventory
	_equipment = null
	if _inventory != null and is_instance_valid(_inventory):
		var owner_body := _inventory.get_parent()
		if owner_body != null:
			_equipment = owner_body.get_node_or_null(^"EquipmentController")
	_blacksmith = blacksmith
	_talk_lines.clear()
	for line in talk_lines:
		var text := String(line).strip_edges()
		if not text.is_empty():
			_talk_lines.append(text)
	_talk_index = 0

	title_label.text = merchant_name

	visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	var prompt := get_tree().get_first_node_in_group(&"interaction_prompt")
	if prompt != null:
		prompt.visible = false

	_show(View.MENU)


func close() -> void:
	if not _open:
		return
	_open = false
	visible = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	var prompt := get_tree().get_first_node_in_group(&"interaction_prompt")
	if prompt != null and prompt.has_method("repaint"):
		prompt.call("repaint")

	closed.emit()


func is_open() -> bool:
	return _open


# ---------- Views ----------

func _show(view: View) -> void:
	_view = view
	menu_view.visible = view == View.MENU
	buy_view.visible = view == View.BUY
	sell_view.visible = view == View.SELL
	smith_view.visible = view == View.SMITH
	talk_view.visible = view == View.TALK
	pearls_label.text = "Pearls  %d" % _pearls()

	match view:
		View.MENU:
			_build_menu()
		View.BUY:
			_build_buy()
		View.SELL:
			_build_sell()
		View.SMITH:
			_build_smith()
		View.TALK:
			_show_talk_page()


func _open_smith(mode: StringName) -> void:
	_smith_mode = mode
	_show(View.SMITH)


func _open_talk() -> void:
	_talk_index = 0
	_show(View.TALK)


func _build_menu() -> void:
	reinforce_button.visible = _blacksmith
	upgrade_button.visible = _blacksmith
	talk_button.disabled = _talk_lines.is_empty()
	buy_button.grab_focus()


# ---------- Buy ----------

func _build_buy() -> void:
	_clear(buy_rows)

	var first_enabled: Button = null

	if _offers.is_empty():
		_add_note(buy_rows, "Nothing for sale.")
	else:
		for i in _offers.size():
			var button := _offer_button(i)
			buy_rows.add_child(button)
			if not button.disabled and first_enabled == null:
				first_enabled = button

	if first_enabled != null:
		first_enabled.grab_focus()
	else:
		buy_back.grab_focus()


func _offer_button(index: int) -> Button:
	var button := Button.new()
	button.custom_minimum_size = Vector2(0, 40)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT

	var offer: Resource = _offers[index]
	if offer == null or offer.get("item") == null:
		button.text = "—"
		button.disabled = true
		return button

	var item: Resource = offer.get("item")
	var price := int(offer.get("price"))
	var item_name := _item_name(item)

	if _sold[index]:
		button.text = "%s — sold" % item_name
		button.disabled = true
	elif price > _pearls():
		button.text = "%s — %d pearls" % [item_name, price]
		button.disabled = true
	else:
		button.text = "%s — %d pearls" % [item_name, price]
		button.pressed.connect(_buy.bind(index))

	return button


func _buy(index: int) -> void:
	if index < 0 or index >= _offers.size() or _sold[index]:
		return
	if _inventory == null or not is_instance_valid(_inventory):
		return
	if not _inventory.has_method("add_item") or not _inventory.has_method("spend_pearls"):
		return

	var offer: Resource = _offers[index]
	if offer == null or offer.get("item") == null:
		return

	if not bool(_inventory.call("spend_pearls", int(offer.get("price")))):
		return

	if not bool(_inventory.call("add_item", offer.get("item"), 1)):
		return

	_sold[index] = true
	_build_buy()
	pearls_label.text = "Pearls  %d" % _pearls()


# ---------- Sell ----------

func _build_sell() -> void:
	_clear(sell_rows)

	var first: Button = null

	if _inventory == null or not is_instance_valid(_inventory):
		_add_note(sell_rows, "Nothing to sell.")
	else:
		for entry in _inventory.entries:
			var item: Resource = entry.item
			if item == null:
				continue

			var price := _sell_price(item)
			var button := Button.new()
			button.custom_minimum_size = Vector2(0, 38)
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.text = "%s  x%d — %d pearls" % [_item_name(item), int(entry.count), price]
			button.pressed.connect(_sell.bind(item))
			sell_rows.add_child(button)
			if first == null:
				first = button

		if first == null:
			_add_note(sell_rows, "Nothing to sell.")

	if first != null:
		first.grab_focus()
	else:
		sell_back.grab_focus()


func _sell(item: Resource) -> void:
	if _inventory == null or not is_instance_valid(_inventory):
		return
	if not _inventory.has_method("remove_item") or not _inventory.has_method("add_pearls"):
		return
	if not bool(_inventory.owns(item)):
		return

	var price := _sell_price(item)
	var remaining := int(_inventory.call("get_count", item))

	# Selling the last copy also clears it out of the loadout, so the
	# player never keeps swinging an item they no longer own.
	if remaining <= 1 and _equipment != null and _equipment.has_method("unequip_item"):
		_equipment.call("unequip_item", item)

	if not bool(_inventory.call("remove_item", item, 1)):
		return

	_inventory.call("add_pearls", price)
	_build_sell()
	pearls_label.text = "Pearls  %d" % _pearls()


func _sell_price(item: Resource) -> int:
	var worth: Variant = item.get("value")
	var base := int(worth) if typeof(worth) == TYPE_INT or typeof(worth) == TYPE_FLOAT else 0
	return maxi(1, int(floor(float(base) * SELL_RATE)))


# ---------- Smith ----------

func _build_smith() -> void:
	var reinforce := _smith_mode == &"reinforce"
	smith_title.text = "Reinforce weapon" if reinforce else "Upgrade weapon"
	_clear(smith_rows)

	var first: Button = null
	var listed: Array[Resource] = []

	if _inventory != null and is_instance_valid(_inventory):
		for entry in _inventory.entries:
			var item: Resource = entry.item
			if not (item is WeaponData) or listed.has(item):
				continue
			listed.append(item)

			var button := _smith_button(item)
			smith_rows.add_child(button)
			if not button.disabled and first == null:
				first = button

	if listed.is_empty():
		_add_note(smith_rows, "No weapons to work on.")

	if first != null:
		first.grab_focus()
	else:
		smith_back.grab_focus()


func _smith_button(item: WeaponData) -> Button:
	var reinforce := _smith_mode == &"reinforce"
	var level := item.reinforce_level if reinforce else item.upgrade_level
	var maximum := REINFORCE_MAX if reinforce else UPGRADE_MAX
	var cost := _smith_cost(item)

	var button := Button.new()
	button.custom_minimum_size = Vector2(0, 40)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.text = "%s  %s%d — %d pearls" % [
		_item_name(item),
		"+" if reinforce else "Rank ",
		level,
		cost,
	]

	if level >= maximum:
		button.text = "%s  %s%d — max" % [
			_item_name(item),
			"+" if reinforce else "Rank ",
			level,
		]
		button.disabled = true
	elif cost > _pearls():
		button.disabled = true
	else:
		button.pressed.connect(_smith_work.bind(item))

	return button


func _smith_cost(item: WeaponData) -> int:
	if _smith_mode == &"reinforce":
		return REINFORCE_BASE_COST * (item.reinforce_level + 1)
	return UPGRADE_BASE_COST * (item.upgrade_level + 1)


func _smith_work(item: WeaponData) -> void:
	if _inventory == null or not is_instance_valid(_inventory):
		return
	if not _inventory.has_method("spend_pearls"):
		return

	var reinforce := _smith_mode == &"reinforce"
	var level := item.reinforce_level if reinforce else item.upgrade_level
	var maximum := REINFORCE_MAX if reinforce else UPGRADE_MAX
	if level >= maximum:
		return

	if not bool(_inventory.call("spend_pearls", _smith_cost(item))):
		return

	if reinforce:
		item.reinforce_level = level + 1
	else:
		item.upgrade_level = level + 1

	_build_smith()
	pearls_label.text = "Pearls  %d" % _pearls()


# ---------- Talk ----------

func _show_talk_page() -> void:
	if _talk_lines.is_empty():
		_show(View.MENU)
		return

	_talk_index = clampi(_talk_index, 0, _talk_lines.size() - 1)
	talk_speaker.text = _merchant_name
	talk_text.text = _talk_lines[_talk_index]

	var last := _talk_index >= _talk_lines.size() - 1
	talk_next.text = "Back" if last else "Continue"
	talk_next.grab_focus()


func _on_talk_next() -> void:
	if _talk_index >= _talk_lines.size() - 1:
		_talk_index = 0
		_show(View.MENU)
		return

	_talk_index += 1
	_show_talk_page()


# ---------- Helpers ----------

func _pearls() -> int:
	if _inventory == null or not is_instance_valid(_inventory):
		return 0
	var value: Variant = _inventory.get("pearls")
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		return int(value)
	return 0


func _item_name(item: Resource) -> String:
	var value: Variant = item.get("display_name")
	if value != null and String(value) != "":
		return String(value)
	return "Item"


func _clear(rows: VBoxContainer) -> void:
	for child in rows.get_children():
		rows.remove_child(child)
		child.queue_free()


func _add_note(rows: VBoxContainer, text: String) -> void:
	var note := Label.new()
	note.text = text
	note.theme_type_variation = &"Hint"
	rows.add_child(note)
