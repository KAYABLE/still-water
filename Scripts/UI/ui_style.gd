class_name UIStyle
extends RefCounted

# ==================================================
# UI STYLE
#
# The game's visual identity, in one place. Nothing
# else in the UI is allowed to hardcode a color — it
# reads from here.
#
#   Background  deep blue-black water, no warm charcoal
#   Panels      translucent midnight blue, cold and sunk
#   Accent      tarnished pale gilt (gothic brass, never bright)
#   Text        cold bone ivory, pale silver secondary
#   Borders     thin engraved slate lines, sharp corners
#   Motion      subtle fades, slow, no bounce
#
# The look is "gothic water": everything sits a few
# fathoms under a cold lake. Nothing in the UI may
# introduce a warm brown or a saturated blue glow —
# depth comes from tone (blue-black / slate), not from
# brightness, and the only warm note is the gilt.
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
const VOID := Color(0.020, 0.035, 0.055)        # #05090E deepest water
const DIM := Color(0.010, 0.020, 0.030, 0.70)   # full-screen dim layer

# ---------- Surfaces ----------
const PANEL := Color(0.043, 0.071, 0.106, 0.94) # #0B121B translucent midnight
const PANEL_RAISED := Color(0.063, 0.110, 0.157) # #101C28 headers / hover
const PANEL_PROMPT := Color(0.031, 0.055, 0.078, 0.90) # #08131A prompt only

# ---------- Lines ----------
const BORDER_WORN := Color(0.141, 0.220, 0.290)  # #24384A 1px resting slate
const BORDER_ACTIVE := Color(0.306, 0.451, 0.529) # #4E7387 focused / available

# ---------- Accent ----------
const GOLD := Color(0.753, 0.706, 0.541)         # #C0B48A pale tarnished gilt
const GOLD_DIM := Color(0.431, 0.416, 0.314)     # #6E6A50 idle / disabled

# ---------- Text ----------
const IVORY := Color(0.863, 0.902, 0.918)        # #DCE6EA cold bone
const MUTED := Color(0.576, 0.651, 0.690)        # #93A6B0 secondary silver
const WHISPER := Color(0.369, 0.439, 0.486)      # #5E707C disabled / hints

# ---------- Semantic ----------
const BLOOD := Color(0.620, 0.231, 0.267)        # #9E3B44 damage, low HP
const VIGOR := Color(0.310, 0.549, 0.525)        # #4F8C86 stamina, cold water

# ---------- Icon treatment ----------
## Multiplier applied to the stock keycap art from input_prompts.
## That art is a cool slate blue, which now sits close to the palette;
## a light cool push keeps grey keycaps from reading warm against it.
## Modulates may exceed 1.0 (they are multipliers, not clamped colours).
## It only neutralises grey keycaps; gamepad buttons keep their brand
## colour, which is correct.
const KEYCAP := Color(0.85, 1.0, 1.15)

# ---------- Geometry ----------
## Godot's default panels are rounded; a gothic frame is cut, not
## rounded. Keep the radius small enough to read as a chiselled edge.
const RADIUS_SMALL := 2
const RADIUS_PANEL := 3
const BORDER_WIDTH := 1

## Panels float a little above the world on a cold shadow instead of
## a bright outline. This is what keeps them from looking like a stock
## engine window.
const SHADOW_SIZE := 10
const SHADOW_OFFSET := Vector2(0, 4)
const SHADOW := Color(0, 0, 0, 0.55)

## Section headers are tracked out, so a short word still reads as a
## carved title rather than a bold label.
const HEADER_TRACKING := 2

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


## `tracking` is extra pixels between glyphs (0 = untouched face).
## FontVariation is returned so callers can treat both cases as a Font.
static func make_serif_font(tracking: int = 0) -> Font:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(SERIF_NAMES)
	if tracking == 0:
		return font

	var tracked := FontVariation.new()
	tracked.base_font = font
	tracked.spacing_glyph = tracking
	return tracked


static func make_numeric_font() -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(NUMERIC_NAMES)
	font.font_weight = 900
	return font


## Flat panel background with the shared worn border and radius.
## `shadow` is off for tight inline chrome (focus rings, slot fills)
## and on for anything that floats above the scene.
static func panel_stylebox(
	bg: Color = PANEL,
	border: Color = BORDER_WORN,
	shadow: bool = true
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_border_width_all(BORDER_WIDTH)
	sb.border_color = border
	sb.set_corner_radius_all(RADIUS_PANEL)
	# Breathing room inside panels; outer padding is per-margin.
	sb.set_content_margin_all(10.0)
	if shadow:
		sb.shadow_color = SHADOW
		sb.shadow_size = SHADOW_SIZE
		sb.shadow_offset = SHADOW_OFFSET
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

	# Headers get their own tracked face; the body face stays tight so
	# long dialogue lines do not gain a ragged measure.
	var header := make_serif_font(HEADER_TRACKING)

	# ---- Label type variations --------------------------
	# Usage: a Label gets theme_type_variation = "PromptText".
	_setup_label_variation(theme, "PromptText", serif, 20, IVORY)
	_setup_label_variation(theme, "SectionHeader", header, 24, GOLD)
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
	theme.set_stylebox("normal", "Button", panel_stylebox(PANEL, BORDER_WORN, false))
	theme.set_stylebox("hover", "Button", panel_stylebox(PANEL_RAISED, BORDER_ACTIVE, false))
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
	var sb := panel_stylebox(VOID, GOLD_DIM, false)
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
