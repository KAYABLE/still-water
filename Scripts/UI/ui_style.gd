class_name UIStyle
extends RefCounted

# ==================================================
# UI STYLE
#
# The game's visual identity, in one place. Nothing
# else in the UI is allowed to hardcode a color — it
# reads from here.
#
#   Background  near-black charcoal / dark stone
#   Panels      translucent dark brown-grey
#   Accent      muted gold, never bright yellow
#   Text        warm ivory
#   Borders     thin, worn, desaturated
#   Motion      subtle fades, slow, no bounce
#
# The project-wide Theme (Resources/UI/ui_theme.tres)
# is generated from this by tools/build_ui_theme.gd,
# so the editor's inspector and the runtime agree.
# Re-run that script after editing these constants:
#
#   godot --headless --path <project> \
#     --script res://tools/build_ui_theme.gd
# ==================================================

# ---------- Backdrop ----------
const VOID := Color(0.051, 0.047, 0.039)        # #0D0C0A
const DIM := Color(0, 0, 0, 0.6)                 # full-screen dim layer

# ---------- Surfaces ----------
const PANEL := Color(0.129, 0.114, 0.094, 0.94) # #211D18 translucent
const PANEL_RAISED := Color(0.180, 0.157, 0.122) # #2E281F headers / hover
const PANEL_PROMPT := Color(0.110, 0.098, 0.082, 0.90) # #1C1915 prompt only

# ---------- Lines ----------
const BORDER_WORN := Color(0.341, 0.306, 0.255)  # #574E41 1px resting
const BORDER_ACTIVE := Color(0.541, 0.451, 0.255) # #8A7341 focused / available

# ---------- Accent ----------
const GOLD := Color(0.690, 0.561, 0.290)         # #B08F4A key icons, highlights
const GOLD_DIM := Color(0.478, 0.400, 0.220)     # #7A6638 idle / disabled

# ---------- Text ----------
const IVORY := Color(0.922, 0.886, 0.816)        # #EBE2D0 primary
const MUTED := Color(0.655, 0.612, 0.533)        # #A79C88 secondary
const WHISPER := Color(0.431, 0.396, 0.353)      # #6E655A disabled / hints

# ---------- Semantic ----------
const BLOOD := Color(0.659, 0.275, 0.227)        # #A8463A damage, low HP
const VIGOR := Color(0.435, 0.545, 0.341)        # #6F8B57 stamina

# ---------- Icon treatment ----------
## Multiplier applied to the stock keycap art from input_prompts.
## That art is a cool slate blue, which fights the warm palette, so
## push it to a warm neutral. Modulates may exceed 1.0 (they are
## multipliers, not clamped colours). It only neutralises grey keycaps;
## gamepad buttons keep their brand colour, which is correct.
const KEYCAP := Color(1.15, 1.0, 0.85)

# ---------- Geometry ----------
const RADIUS_SMALL := 4
const RADIUS_PANEL := 6
const BORDER_WIDTH := 1

# ---------- Type ----------
## Warm serif for headings and prompts. SystemFont means no font
## files to install; every name resolves on Windows and falls
## through the list gracefully elsewhere.
## Plain arrays (not PackedStringArray) so they stay const-able.
const SERIF_NAMES := [
	"Palatino Linotype",
	"Georgia",
	"Cambria",
	"Times New Roman",
]

## Existing project face, kept for dense numerics (HP/stamina
## counters), where a heavy weight reads better than a serif.
const NUMERIC_NAMES := [
	"SimSun-ExtB",
]


static func make_serif_font() -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(SERIF_NAMES)
	return font


static func make_numeric_font() -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(NUMERIC_NAMES)
	font.font_weight = 900
	return font


## Flat panel background with the shared worn border and radius.
static func panel_stylebox(bg: Color = PANEL, border: Color = BORDER_WORN) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_border_width_all(BORDER_WIDTH)
	sb.border_color = border
	sb.set_corner_radius_all(RADIUS_PANEL)
	# Breathing room inside panels; outer padding is per-margin.
	sb.set_content_margin_all(10.0)
	return sb


## Build the project-wide Theme. Everything not listed here falls
## back to Godot's defaults, and any explicit theme_override on an
## existing node still wins — so adopting this cannot break the
## HUD or InventoryMenu as they stand today.
static func build_theme() -> Theme:
	var theme := Theme.new()

	# The serif must exist before the type variations that use it.
	var serif := make_serif_font()
	theme.default_font = serif
	theme.default_font_size = 16

	# ---- Label type variations --------------------------
	# Usage: a Label gets theme_type_variation = "PromptText".
	_setup_label_variation(theme, "PromptText", serif, 20, IVORY)
	_setup_label_variation(theme, "SectionHeader", serif, 24, GOLD)
	_setup_label_variation(theme, "Body", null, 16, IVORY)
	_setup_label_variation(theme, "Stat", null, 14, MUTED)
	_setup_label_variation(theme, "Hint", null, 13, MUTED)
	_setup_label_variation(theme, "Whisper", null, 13, WHISPER)

	# ---- Panel ------------------------------------------
	theme.set_stylebox("panel", "Panel", panel_stylebox())

	# ---- PanelContainer ---------------------------------
	theme.set_stylebox("panel", "PanelContainer", panel_stylebox())

	# ---- Button -----------------------------------------
	# Buttons are rare in this UI (inventory tabs, menu rows);
	# keep them restrained: raised fill, worn border, gold on focus.
	theme.set_stylebox("normal", "Button", panel_stylebox(PANEL, BORDER_WORN))
	theme.set_stylebox("hover", "Button", panel_stylebox(PANEL_RAISED, BORDER_ACTIVE))
	theme.set_stylebox("pressed", "Button", _pressed_stylebox())
	theme.set_stylebox("focus", "Button", _focus_stylebox())
	theme.set_color("font_color", "Button", IVORY)
	theme.set_color("font_hover_color", "Button", IVORY)
	theme.set_color("font_pressed_color", "Button", GOLD)
	theme.set_color("font_focus_color", "Button", GOLD)
	theme.set_color("font_disabled_color", "Button", WHISPER)
	theme.set_font_size("font_size", "Button", 16)

	# ---- ProgressBar ------------------------------------
	# Used by the interaction hold bar and, later, any meter.
	var track := StyleBoxFlat.new()
	track.bg_color = VOID
	track.set_corner_radius_all(RADIUS_SMALL)
	theme.set_stylebox("background", "ProgressBar", track)
	var fill := StyleBoxFlat.new()
	fill.bg_color = GOLD
	fill.set_corner_radius_all(RADIUS_SMALL)
	theme.set_stylebox("fill", "ProgressBar", fill)

	# ---- Labels (base) ----------------------------------
	theme.set_color("font_color", "Label", IVORY)

	return theme


static func _setup_label_variation(
	theme: Theme,
	variation: String,
	font: Font,
	size: int,
	color: Color
) -> void:
	theme.set_type_variation(variation, "Label")
	if font != null:
		theme.set_font("font", variation, font)
	theme.set_font_size("font_size", variation, size)
	theme.set_color("font_color", variation, color)


static func _pressed_stylebox() -> StyleBoxFlat:
	var sb := panel_stylebox(VOID, GOLD_DIM)
	return sb


static func _focus_stylebox() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	# Focus draws a line only; the fill stays put so pressing a
	# button never flashes.
	sb.bg_color = Color(0, 0, 0, 0)
	sb.set_border_width_all(BORDER_WIDTH)
	sb.border_color = GOLD
	sb.set_corner_radius_all(RADIUS_SMALL)
	return sb
