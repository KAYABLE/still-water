class_name PearlCounter
extends Control

# ==================================================
# PEARL COUNTER
#
# The purse, bottom-right of the screen. A pearl is drawn
# procedurally (no texture to import) with the number of
# pearls beside it.
#
# When an enemy dies it calls spawn_from_world(). A small
# cluster of pearls lifts out of the corpse, arcs across
# the screen and lands in the icon, adding their value as
# each one arrives. The number rolls up to the new total
# instead of snapping, so a kill reads as a payment.
#
# The purse itself lives on the player's Inventory node
# (the same balance merchants spend); this node only
# presents it.
# ==================================================

## Emitted whenever pearls are added by a flight, after the streak that
## granted them is known. Handy for future "pearls gained" popups.
signal pearls_arrived(total: int)

@export var icon_radius: float = 13.0

## Distance from the screen corner to the centre of the pearl icon.
@export var edge_margin: Vector2 = Vector2(36.0, 38.0)

## How long one pearl takes to travel from the corpse to the purse.
@export var flight_time: float = 0.62

## How far the flight bows sideways, in pixels, at the midpoint.
@export var flight_arc: float = 70.0

## Never spawn more than this many pearls per kill; the value is
## divided between them so a boss still pays its full reward.
@export var max_orbs: int = 12

@onready var amount_label: Label = $Amount

var _inventory: Node = null

## Shown number, eased toward the real balance so purchases and gains
## both roll instead of jumping.
var _displayed: float = 0.0

## 0..1 flash, restarted every time a pearl lands.
var _pulse: float = 0.0

## One entry per pearl in flight.
var _flights: Array[Dictionary] = []


func _ready() -> void:
	add_to_group(&"pearl_counter")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_resolve_inventory()
	if _inventory != null:
		_displayed = float(_inventory.get("pearls"))

	_refresh_label()
	resized.connect(queue_redraw)


func _process(delta: float) -> void:
	if _inventory == null:
		_resolve_inventory()

	_update_flights(delta)
	_update_display(delta)

	_pulse = maxf(0.0, _pulse - delta * 1.8)
	queue_redraw()


# --------------------------------------------------
# Purse
# --------------------------------------------------

func _resolve_inventory() -> void:
	var player := get_tree().get_first_node_in_group(&"player")
	if player == null:
		return

	var node := player.get_node_or_null(^"Inventory")
	if node != null and node.has_method("add_pearls"):
		_inventory = node


func _update_display(delta: float) -> void:
	var target := float(_inventory.get("pearls")) if _inventory != null else _displayed
	if is_equal_approx(_displayed, target):
		return

	# Fast when the gap is large (a boss drop), gentle for small changes.
	var speed := maxf(90.0, absf(target - _displayed) * 7.0)
	_displayed = move_toward(_displayed, target, speed * delta)
	_refresh_label()


func _refresh_label() -> void:
	if amount_label != null:
		amount_label.text = str(int(round(_displayed)))


# --------------------------------------------------
# Kill payout
# --------------------------------------------------

## Spawn the flying pearls for `amount` at a world position. Called by
## Enemy on death; the purse is not credited until they land.
func spawn_from_world(world_position: Vector3, amount: int) -> void:
	if amount <= 0:
		return

	if _inventory == null:
		# No purse to animate into (HUD missing): pay immediately so a
		# kill can never silently lose its reward.
		_resolve_inventory()
		if _inventory == null:
			return

	var camera := get_viewport().get_camera_3d()
	if camera == null:
		_credit(amount)
		return

	# A death behind the camera still needs a sensible origin; use a
	# point just in front of the lens rather than unprojecting garbage.
	var point := world_position
	if camera.is_position_behind(point):
		point = camera.global_position - camera.global_basis.z * 3.0

	_spawn_payload(camera.unproject_position(point), amount)


func _spawn_payload(start: Vector2, amount: int) -> void:
	var orbs := mini(maxi(amount, 1), max_orbs)
	var share := amount / orbs
	var remainder := amount % orbs

	var target := _icon_center()
	for i in orbs:
		var value := share + (1 if i < remainder else 0)
		if value <= 0:
			continue

		# Fan the pearls out so the streak reads as a handful, not one
		# dot moving.
		var offset := Vector2(
			sin(float(i) * 2.3) * 22.0,
			-16.0 - cos(float(i) * 1.7) * 26.0
		)
		var from := start + offset
		var control := (from + target) * 0.5 + Vector2(
			-flight_arc,
			-absf(target.x - from.x) * 0.18
		)

		_flights.append({
			"from": from,
			"control": control,
			"t": -0.035 * i,
			"amount": value,
		})


func _update_flights(delta: float) -> void:
	if _flights.is_empty():
		return

	var remaining: Array[Dictionary] = []
	for flight in _flights:
		flight["t"] = float(flight["t"]) + delta / maxf(flight_time, 0.05)
		if float(flight["t"]) < 0.0:
			remaining.append(flight)
			continue

		if float(flight["t"]) >= 1.0:
			_credit(int(flight["amount"]))
			continue

		remaining.append(flight)

	_flights = remaining


func _credit(amount: int) -> void:
	if amount <= 0 or _inventory == null:
		return

	_inventory.call("add_pearls", amount)
	_pulse = 1.0
	pearls_arrived.emit(int(_inventory.get("pearls")))


# --------------------------------------------------
# Drawing
# --------------------------------------------------

func _icon_center() -> Vector2:
	return Vector2(size.x - edge_margin.x, size.y - edge_margin.y)


func _draw() -> void:
	if size.x < 32.0 or size.y < 32.0:
		return

	var center := _icon_center()

	for flight in _flights:
		var t := float(flight["t"])
		if t < 0.0:
			continue
		var eased := 1.0 - pow(1.0 - clampf(t, 0.0, 1.0), 3.0)
		var origin: Vector2 = flight["from"]
		var control: Vector2 = flight["control"]
		var position := _bezier(origin, control, center, eased)
		var radius := lerpf(7.0, 3.0, eased)
		draw_circle(position, radius + 3.0, Color(UIStyle.GOLD, 0.10))
		draw_circle(position, radius, UIStyle.IVORY)
		draw_circle(
			position + Vector2(-radius * 0.3, -radius * 0.32),
			radius * 0.3,
			Color(1.0, 1.0, 1.0, 0.8)
		)

	# Landing ripple, so the icon acknowledges each pearl.
	if _pulse > 0.0:
		draw_arc(
			center,
			icon_radius + 6.0 + (1.0 - _pulse) * 12.0,
			0.0,
			TAU,
			48,
			Color(UIStyle.GOLD, _pulse * 0.55),
			1.5
		)

	var scale_amount := 1.0 + _pulse * 0.12
	_draw_pearl(center, icon_radius * scale_amount)


func _draw_pearl(center: Vector2, radius: float) -> void:
	# Cold halo, then the pearl body, then a highlight and the tarnished
	# rim that ties it to the rest of the UI.
	draw_circle(center, radius + 6.0, Color(UIStyle.GOLD, 0.07))
	draw_circle(center, radius, UIStyle.IVORY)
	draw_circle(
		center + Vector2(-radius * 0.3, -radius * 0.34),
		radius * 0.3,
		Color(1.0, 1.0, 1.0, 0.85)
	)
	draw_arc(center, radius, 0.0, TAU, 40, UIStyle.GOLD_DIM, 1.5)


func _bezier(from: Vector2, control: Vector2, to: Vector2, t: float) -> Vector2:
	var inverse := 1.0 - t
	return (
		from * inverse * inverse
		+ control * 2.0 * inverse * t
		+ to * t * t
	)
