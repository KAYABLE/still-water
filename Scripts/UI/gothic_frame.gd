class_name GothicFrame
extends Control

# ==================================================
# GOTHIC FRAME
#
# A carved border drawn inside a panel. The panel's
# stylebox supplies the fill; this node supplies the
# ornament, so menus keep their layout and margins
# untouched.
#
# Three marks, all procedural (no textures, no 9-patch
# to slice, correct at any size):
#
#   hairline   a second border just inside the panel's
#   inner line  engraved accent rule
#   brackets   double corner legs + a diamond finial
#   crest      one small diamond at the top centre
#
# Add it as the first child of a PanelContainer. That
# container stretches its children to the content rect,
# so the frame tracks resizes with no code.
#
# Colours come from UIStyle at runtime; the exports use
# alpha 0 as "follow the theme". Override them only for
# a variant frame (e.g. a hostile dialogue).
# ==================================================

## Distance from the panel edge to the accent rule.
@export var inset: float = 5.0

## Length of each corner leg, in pixels.
@export var corner_length: float = 15.0

## Gap between the accent rule and the corner bracket.
@export var bracket_inset: float = 3.0

@export var show_crest: bool = true

## Alpha 0 = UIStyle.GOLD_DIM.
@export var accent: Color = Color(0, 0, 0, 0)

## Alpha 0 = UIStyle.BORDER_WORN.
@export var hairline: Color = Color(0, 0, 0, 0)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if accent.a == 0.0:
		accent = UIStyle.GOLD_DIM
	if hairline.a == 0.0:
		hairline = UIStyle.BORDER_WORN
	resized.connect(queue_redraw)
	queue_redraw()


func _draw() -> void:
	var area := size
	if area.x < 48.0 or area.y < 48.0:
		return

	# Trace the panel's own edge: on a translucent panel this reads as
	# the first of two engraved lines rather than a second border.
	var edge := Rect2(Vector2(0.5, 0.5), area - Vector2.ONE)
	draw_rect(edge, hairline, false, 1.0)

	var pad := Vector2.ONE * (inset + 0.5)
	var inner := Rect2(pad, area - Vector2.ONE * (inset * 2.0 + 1.0))
	if inner.size.x < 24.0 or inner.size.y < 24.0:
		return
	draw_rect(inner, accent, false, 1.0)

	# Corner brackets sit inside the accent rule, so the eye reads a
	# frame within a frame instead of a single flat outline.
	var brackets := inner.grow(-bracket_inset)
	_corner(brackets.position, 1.0, 1.0)
	_corner(Vector2(brackets.end.x, brackets.position.y), -1.0, 1.0)
	_corner(Vector2(brackets.position.x, brackets.end.y), 1.0, -1.0)
	_corner(brackets.end, -1.0, -1.0)

	if show_crest:
		_crest(Vector2(area.x * 0.5, inner.position.y))


## One bracketed corner. `dx`/`dy` point into the rectangle.
func _corner(corner: Vector2, dx: float, dy: float) -> void:
	var leg := corner_length
	draw_line(corner, corner + Vector2(dx * leg, 0.0), accent, 1.0)
	draw_line(corner, corner + Vector2(0.0, dy * leg), accent, 1.0)

	# Second, shorter leg set a few pixels further in: the double rule
	# is what makes the corner look cut into the panel.
	var inner_corner := corner + Vector2(dx * 3.0, dy * 3.0)
	var short := maxf(leg - 6.0, 4.0)
	draw_line(inner_corner, inner_corner + Vector2(dx * short, 0.0), accent, 1.0)
	draw_line(inner_corner, inner_corner + Vector2(0.0, dy * short), accent, 1.0)

	_diamond(corner, 3.0)


## Small diamond finial on the top rule, flanked by two short ticks.
func _crest(point: Vector2) -> void:
	var gap := 9.0
	var reach := 26.0
	draw_line(
		point - Vector2(reach, 0.0),
		point - Vector2(gap, 0.0),
		accent,
		1.0
	)
	draw_line(
		point + Vector2(gap, 0.0),
		point + Vector2(reach, 0.0),
		accent,
		1.0
	)
	_diamond(point, 5.0)


func _diamond(center: Vector2, radius: float) -> void:
	var points := PackedVector2Array([
		center + Vector2(0.0, -radius),
		center + Vector2(radius, 0.0),
		center + Vector2(0.0, radius),
		center + Vector2(-radius, 0.0),
	])
	draw_colored_polygon(points, accent)
