class_name CarPhysics
extends Resource
## Pure vehicle dynamics: tuning parameters + a stateless step function.
## Knows nothing about nodes, input or the track. One resource can be shared
## by many cars because all per-car data lives in CarPhysics.State.
## Units: pixels, seconds, radians. Car forward = local +X.


## Normalized driver/AI commands.
class Controls:
	var throttle: float = 0.0 ## -1 (reverse/brake) .. 1 (accelerate)
	var steering: float = 0.0 ## -1 (left) .. 1 (right)
	var brake: float = 0.0 ## 0 .. 1
	var handbrake: float = 0.0 ## 0 .. 1

	func set_values(p_throttle: float, p_steering: float, p_brake: float, p_handbrake: float) -> void:
		throttle = clampf(p_throttle, -1.0, 1.0)
		steering = clampf(p_steering, -1.0, 1.0)
		brake = clampf(p_brake, 0.0, 1.0)
		handbrake = clampf(p_handbrake, 0.0, 1.0)


## Per-car dynamic state.
class State:
	var velocity: Vector2 = Vector2.ZERO
	var angular_velocity: float = 0.0
	var rotation: float = 0.0
	var steer: float = 0.0 ## Smoothed steering (-1..1), what the wheels actually do.
	var forward_speed: float = 0.0
	var lateral_speed: float = 0.0
	var slip_angle: float = 0.0
	var drift: float = 0.0 ## 0..1 drift intensity.


@export_group("Engine")
@export var engine_acceleration: float = 560.0
@export var max_forward_speed: float = 900.0
@export var reverse_acceleration: float = 320.0
@export var max_reverse_speed: float = 240.0

@export_group("Braking")
@export var brake_deceleration: float = 1000.0
@export var handbrake_deceleration: float = 260.0

@export_group("Resistance")
## Constant deceleration when coasting (px/s^2).
@export var rolling_resistance: float = 50.0
## Linear longitudinal drag (1/s).
@export var forward_friction: float = 0.08
## Quadratic aero drag (1/px).
@export var air_drag: float = 0.00015
## Lateral grip: how fast sideways velocity is killed (1/s).
@export var lateral_friction: float = 10.0

@export_group("Steering")
@export var wheelbase: float = 28.0
@export_range(0.05, 1.2) var max_steer_angle: float = 0.6
## Fraction of steering lock left at top speed.
@export_range(0.05, 1.0) var high_speed_steer_factor: float = 0.35
@export var steer_speed: float = 5.0
@export var steer_return_speed: float = 8.0
## Max cornering acceleration grip allows (px/s^2). Caps yaw rate at speed.
@export var max_lateral_acceleration: float = 1500.0
## Yaw response rate (1/s). Lower = more rotational inertia.
@export var yaw_response: float = 10.0

@export_group("Drift")
@export_range(0.0, 1.0) var handbrake_grip_factor: float = 0.15
@export var handbrake_yaw_boost: float = 1.7
## Slip angle (rad) above which the tires are sliding.
@export var drift_slip_threshold: float = 0.22
## Grip multiplier while sliding: keeps a drift going once started.
@export_range(0.0, 1.0) var sliding_grip_factor: float = 0.55
@export var drift_min_speed: float = 150.0


## Advance one tick. surface_grip scales grip, surface_drag scales resistance.
func step(s: State, c: Controls, surface_grip: float, surface_drag: float, dt: float) -> void:
	# Steering wheel smoothing (wheels can't snap).
	var steer_rate: float = steer_speed if absf(c.steering) > absf(s.steer) else steer_return_speed
	s.steer = move_toward(s.steer, c.steering, steer_rate * dt)

	var fwd: Vector2 = Vector2.from_angle(s.rotation)
	var right: Vector2 = Vector2(-fwd.y, fwd.x)
	var vf: float = s.velocity.dot(fwd)
	var vl: float = s.velocity.dot(right)

	# Longitudinal: engine / reverse / braking via throttle direction.
	var accel: float = 0.0
	if c.throttle > 0.0:
		if vf < -5.0:
			accel = brake_deceleration * c.throttle
		else:
			var r: float = clampf(vf / max_forward_speed, 0.0, 1.0)
			accel = engine_acceleration * c.throttle * (1.0 - r * r)
	elif c.throttle < 0.0:
		if vf > 5.0:
			accel = brake_deceleration * c.throttle
		else:
			var r: float = clampf(-vf / max_reverse_speed, 0.0, 1.0)
			accel = reverse_acceleration * c.throttle * (1.0 - r * r)
	vf += accel * dt

	# Resistive forces always pull toward zero, never past it.
	var resist: float = (rolling_resistance + absf(vf) * forward_friction) * surface_drag \
		+ vf * vf * air_drag \
		+ brake_deceleration * c.brake \
		+ handbrake_deceleration * c.handbrake
	vf = move_toward(vf, 0.0, resist * dt)
	vf = clampf(vf, -max_reverse_speed, max_forward_speed)

	# Lateral grip.
	var speed: float = sqrt(vf * vf + vl * vl)
	var slip: float = atan2(absf(vl), maxf(absf(vf), 1.0))
	var grip: float = lateral_friction * surface_grip
	grip *= lerpf(1.0, handbrake_grip_factor, c.handbrake)
	if slip > drift_slip_threshold and speed > drift_min_speed:
		grip *= sliding_grip_factor
	vl *= exp(-grip * dt)

	# Yaw: bicycle model, steering lock fades with speed, capped by grip.
	var speed_ratio: float = clampf(absf(vf) / max_forward_speed, 0.0, 1.0)
	var steer_angle: float = s.steer * max_steer_angle * lerpf(1.0, high_speed_steer_factor, speed_ratio)
	var target_yaw: float = vf / wheelbase * tan(steer_angle)
	var yaw_limit: float = max_lateral_acceleration * surface_grip / maxf(absf(vf), 1.0)
	var boost: float = lerpf(1.0, handbrake_yaw_boost, c.handbrake)
	target_yaw = clampf(target_yaw * boost, -yaw_limit * boost, yaw_limit * boost)
	s.angular_velocity = lerpf(s.angular_velocity, target_yaw, 1.0 - exp(-yaw_response * dt))
	s.rotation = wrapf(s.rotation + s.angular_velocity * dt, -PI, PI)

	# Velocity stays in world space; the new heading turns part of it into slip.
	s.velocity = fwd * vf + right * vl
	s.forward_speed = vf
	s.lateral_speed = vl
	s.slip_angle = slip
	s.drift = clampf((slip - 0.08) / 0.5, 0.0, 1.0) * clampf((speed - 80.0) / 200.0, 0.0, 1.0)
