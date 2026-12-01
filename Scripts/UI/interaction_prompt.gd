extends Control

# ==================================================
# INTERACTION PROMPT
#
# Bottom-centre contextual prompt. Four states, no
# animation beyond an instant show/hide:
#
#   hidden       no targetable zone in range
#   available    ivory text, gold key icon
#   holding      same, hold bar filling underneath
#   unavailable  everything drops to whisper
#
# It only listens — all targeting and input live in
# PlayerInteractor, so this node can be repositioned
# or swapped without touching gameplay.
#
# Colours are read from UIStyle rather than the Theme
# on purpose: the unavailable state has to override
# whatever the theme supplies, and mixing the two
# would make the palette hard to reason about.
# ==================================================

## Second line under the prompt text.
@export var hint_text: String = "Interact"

@onready var prompt_text: Label = $Center/Box/Panel/Row/Texts/PromptText
@onready var sub_text: Label = $Center/Box/Panel/Row/Texts/SubText
@onready var key_icon: ActionPrompt = $Center/Box/Panel/Row/KeyIcon
@onready var hold_bar: ProgressBar = $Center/Box/HoldBar

var _interactor: PlayerInteractor = null


func _ready() -> void:
	# Start hidden: a prompt must never flash on frame 1.
	visible = false
	hold_bar.visible = false
	hold_bar.value = 0.0
	sub_text.text = hint_text

	# Group lookup, so a full-screen menu can yield the screen to it
	# without holding a path into the HUD scene.
	add_to_group(&"interaction_prompt")

	_interactor = _resolve_interactor()
	if _interactor == null:
		push_warning(
			"InteractionPrompt: no node in group 'player_interactor' — prompts will not show."
		)
		return

	_interactor.target_changed.connect(_on_target_changed)
	_interactor.hold_changed.connect(_on_hold_changed)

	# The Player readies before the HUD, so the interactor may
	# already own a target. Pull it for the first paint instead
	# of waiting a frame and flashing empty.
	_apply_target(_interactor.current)


# ---------- Presentation ----------

func _on_target_changed(zone: InteractionZone) -> void:
	_apply_target(zone)


func _apply_target(zone: InteractionZone) -> void:
	if zone == null or not is_instance_valid(zone) or not zone.is_targetable():
		_hide_prompt()
		return

	var available := zone.is_available()

	prompt_text.text = zone.get_prompt_text()

	var primary := UIStyle.IVORY if available else UIStyle.WHISPER
	var secondary := UIStyle.MUTED if available else UIStyle.WHISPER
	# The tint warms the stock keycap in both states; disabled multiplies
	# a further GOLD_DIM on top so it drops to a dark warm brown.
	var icon_tint := (
		UIStyle.KEYCAP if available else UIStyle.KEYCAP * UIStyle.GOLD_DIM
	)

	prompt_text.add_theme_color_override("font_color", primary)
	sub_text.add_theme_color_override("font_color", secondary)
	key_icon.self_modulate = icon_tint

	# Only a hold interaction gets a bar, and only once the hold
	# actually starts — an empty track parked under every press-to-use
	# object is noise. Before the press, the sub-line says "Hold"
	# instead, so the requirement is still visible.
	var needs_hold := zone.is_holding_required()
	sub_text.text = "Hold" if needs_hold else hint_text
	sub_text.visible = true
	hold_bar.visible = false
	hold_bar.value = 0.0
	visible = true


func _hide_prompt() -> void:
	visible = false
	sub_text.visible = true
	hold_bar.visible = false
	hold_bar.value = 0.0


## Repaint from whatever the interactor is currently pointing at.
## Menus call this on close: while the tree is paused the interactor
## does not run, so it will not re-emit target_changed for us and the
## prompt would otherwise stay stuck in whatever state it was frozen in.
func repaint() -> void:
	_apply_target(_interactor.current if _interactor != null else null)


func _on_hold_changed(progress: float, active: bool) -> void:
	if not visible:
		return

	# The sub-line and the bar share one slot: swap them rather than
	# stacking, so the prompt never grows a second line mid-hold.
	hold_bar.visible = active
	sub_text.visible = not active

	if active:
		hold_bar.value = clampf(progress * 100.0, 0.0, 100.0)
	else:
		hold_bar.value = 0.0


# ---------- Resolution ----------

func _resolve_interactor() -> PlayerInteractor:
	var tree := get_tree()
	if tree == null:
		return null
	# Group lookup, so the prompt works regardless of whether it
	# hangs off the HUD or the map — same trick as InteractionZone.
	return tree.get_first_node_in_group(&"player_interactor") as PlayerInteractor
