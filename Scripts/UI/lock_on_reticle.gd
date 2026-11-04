class_name LockOnReticle
extends Control

@export var ring_radius: float = 26.0
@export var line_width: float = 2.0
@export var color: Color = Color(1, 1, 1, 0.9)
@export var bracket_length: float = 10.0
@export var bracket_gap: float = 6.0
@export var pulse_speed: float = 4.0
@export var pulse_amount: float = 0.06
@export var debug_center_on_start: bool = true

var _pulse: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	if debug_center_on_start:
		show_at(get_viewport_rect().size * 0.5)
	else:
		hide_reticle()


func _process(delta: float) -> void:
	if not visible:
		return

	_pulse += delta * pulse_speed
	queue_redraw()


func show_at(screen_position: Vector2) -> void:
	position = screen_position - size * 0.5
	show()


func hide_reticle() -> void:
	hide()


func _draw() -> void:
	var center := size * 0.5
	var radius := ring_radius * (1.0 + sin(_pulse) * pulse_amount)

	draw_arc(center, radius, 0.0, TAU, 64, color, line_width, true)

	for i in 4:
		var angle := deg_to_rad(45.0 + i * 90.0)
		var dir := Vector2(cos(angle), sin(angle))
		var tangent := Vector2(-dir.y, dir.x)
		var base := center + dir * (radius + bracket_gap)

		draw_line(
			base,
			base + tangent * bracket_length * 0.5,
			color,
			line_width,
			true
		)
		draw_line(
			base,
			base - tangent * bracket_length * 0.5,
			color,
			line_width,
			true
		)
