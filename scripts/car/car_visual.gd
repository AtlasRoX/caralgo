extends Node2D
## Placeholder top-down car art + debug vectors. Reads the parent Car only.

const LENGTH := 46.0
const WIDTH := 24.0

## Global toggle: draw car index labels.
static var show_labels: bool = false

@onready var car: Car = get_parent() as Car


func _process(_delta: float) -> void:
	if car and car.is_physics_processing() and is_visible_in_tree():
		queue_redraw()


func _draw() -> void:
	if car == null:
		return
	var body: Color = car.body_color
	var steer: float = car.state.steer * car.physics.max_steer_angle
	var hl := LENGTH * 0.5
	var hw := WIDTH * 0.5

	# Shadow.
	draw_rect(Rect2(-hl + 3, -hw + 3, LENGTH, WIDTH), Color(0, 0, 0, 0.3))
	# Wheels (front ones steer).
	for x in [-hl + 9.0, hl - 11.0]:
		for y in [-hw, hw]:
			var angle: float = steer if x > 0.0 else 0.0
			draw_set_transform(Vector2(x, y), angle)
			draw_rect(Rect2(-6, -3, 12, 6), Color(0.08, 0.08, 0.08))
	draw_set_transform(Vector2.ZERO)
	# Body with tapered nose.
	draw_colored_polygon(PackedVector2Array([
		Vector2(-hl, -hw + 2), Vector2(hl - 10, -hw + 1), Vector2(hl, -5),
		Vector2(hl, 5), Vector2(hl - 10, hw - 1), Vector2(-hl, hw - 2)]), body)
	# Rear wing.
	draw_rect(Rect2(-hl - 2, -hw, 5, WIDTH), body.darkened(0.45))
	# Racing stripe + cockpit.
	draw_line(Vector2(-hl + 4, 0), Vector2(hl - 2, 0), Color(1, 1, 1, 0.85), 3.0)
	draw_circle(Vector2(-3, 0), 5.5, Color(0.1, 0.12, 0.18))
	draw_rect(Rect2(3, -5, 4, 10), Color(0.55, 0.75, 0.95, 0.9))
	# Headlights mark the front; brake lights glow when braking.
	draw_circle(Vector2(hl - 2, -6), 2.0, Color(1, 0.95, 0.6))
	draw_circle(Vector2(hl - 2, 6), 2.0, Color(1, 0.95, 0.6))
	var braking: bool = car.controls.brake > 0.05 or (car.controls.throttle < -0.05 and car.state.forward_speed > 5.0)
	var tail: Color = Color(1, 0.1, 0.1) if braking else Color(0.45, 0.05, 0.05)
	draw_rect(Rect2(-hl, -hw + 3, 2, 4), tail)
	draw_rect(Rect2(-hl, hw - 7, 2, 4), tail)

	# Drift: smoke puffs off the rear tires.
	var d: float = car.state.drift
	if d > 0.15:
		var smoke := Color(0.9, 0.9, 0.9, 0.25 * d)
		draw_circle(Vector2(-hl - 4, -hw), 6.0 + 6.0 * d, smoke)
		draw_circle(Vector2(-hl - 4, hw), 6.0 + 6.0 * d, smoke)

	if car.debug_draw:
		_draw_debug()
	if show_labels:
		draw_set_transform(Vector2.ZERO, -car.global_rotation)
		draw_string(ThemeDB.fallback_font, Vector2(-10, -20), car.name.trim_prefix("Car"), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)
		draw_set_transform(Vector2.ZERO)


func _draw_debug() -> void:
	var inv: float = -car.global_rotation
	var s: CarPhysics.State = car.state
	var scale_v: float = 0.15
	draw_line(Vector2.ZERO, s.velocity.rotated(inv) * scale_v, Color(0.2, 1, 0.2), 2.0) # Velocity.
	draw_line(Vector2.ZERO, Vector2(s.forward_speed, 0) * scale_v, Color(0.3, 0.5, 1), 2.0) # Forward.
	draw_line(Vector2.ZERO, Vector2(0, s.lateral_speed) * scale_v, Color(1, 0.3, 0.3), 2.0) # Lateral.
	draw_arc(Vector2.ZERO, 30.0, 0.0, s.angular_velocity, 16, Color(1, 1, 0), 2.0) # Yaw rate.
