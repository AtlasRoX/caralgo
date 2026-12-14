extends CanvasLayer
## Development HUD: car telemetry. Assumes 10 px = 1 m for km/h display.

const PX_PER_METER := 10.0

@export var car: Car
@export var ai: AIController

@onready var _label: Label = $Panel/Label


func _process(_delta: float) -> void:
	if car == null:
		return
	var c: CarPhysics.Controls = car.controls
	var s: CarPhysics.State = car.state
	_label.text = "\n".join([
		"Speed      %5.0f km/h  (%4.0f px/s)" % [car.get_speed() / PX_PER_METER * 3.6, car.get_speed()],
		"Forward    %+6.0f   Lateral %+5.0f" % [s.forward_speed, s.lateral_speed],
		"Throttle   %+5.2f" % c.throttle,
		"Steering   %+5.2f  (wheels %+5.2f)" % [c.steering, s.steer],
		"Brake      %5.2f   Handbrake %4.2f" % [c.brake, c.handbrake],
		"Drift      %5.2f  %s" % [s.drift, _bar(s.drift)],
		"Off-track  %s" % ("YES" if car.is_off_track else "no"),
		"Vectors    %s   FPS %d" % ["on" if car.debug_draw else "off", Engine.get_frames_per_second()],
		"Heading    %+6.1f deg" % rad_to_deg(car.get_heading()),
		"Edges L/R  %4.0f / %4.0f px" % [car.get_boundary_distances().x, car.get_boundary_distances().y],
		"Sensors    %s" % _fmt(car.get_sensor_readings()),
		"Control    %s" % ("AI  net " + ai.network.describe() + "  seed %d" % ai.rng_seed if ai and ai.is_active() else "keyboard"),
		"NN out     %s" % (_fmt(ai.outputs) if ai and ai.is_active() else "-"),
		"",
		"W/S throttle-brake-reverse  A/D steer  Space handbrake",
		"R reset  C follow cam  F fit track  F3 vectors  F4 sensors  T AI/manual  N new net  Wheel zoom",
	])


func _bar(v: float) -> String:
	var n: int = int(round(v * 10.0))
	return "[" + "#".repeat(n) + ".".repeat(10 - n) + "]"


func _fmt(values: PackedFloat32Array) -> String:
	var parts: PackedStringArray = []
	for v in values:
		parts.append("%.2f" % v)
	return " ".join(parts)
