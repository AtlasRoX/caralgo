// Batched AI-car simulation: vehicle dynamics, wall collision, ray sensors,
// neural networks and lap/fitness bookkeeping for many cars at once.
// Mirrors scripts/car/car_physics.gd, car.gd, car_sensors.gd,
// ai_controller.gd and fitness_evaluator.gd (GDScript = reference path).
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/array.hpp>

#include <vector>
#include <cstdint>

namespace caralgo {

struct V2 {
	float x = 0, y = 0;
	V2() = default;
	V2(float ax, float ay) : x(ax), y(ay) {}
	V2 operator+(V2 o) const { return {x + o.x, y + o.y}; }
	V2 operator-(V2 o) const { return {x - o.x, y - o.y}; }
	V2 operator*(float s) const { return {x * s, y * s}; }
	float dot(V2 o) const { return x * o.x + y * o.y; }
	float cross(V2 o) const { return x * o.y - y * o.x; }
	float len_sq() const { return x * x + y * y; }
};

enum Status : int32_t { RUNNING = 0, FINISHED, CRASHED, OFF_TRACK, STUCK, WRONG_WAY, TIMEOUT, PARKED };

struct CarState {
	V2 pos, vel;
	float rot = 0, ang_vel = 0, steer = 0;
	float vf = 0, vl = 0, slip = 0, drift = 0;
	// Controls.
	float c_throttle = 0, c_steer = 0, c_brake = 0, c_handbrake = 0;
	int decision_tick = 0;
	// Track.
	int track_index = -1;
	bool off_track = false;
	// Evaluation.
	int32_t status = PARKED;
	float progress = 0, max_progress = 0, last_s = 0, time = 0, lap_time = -1;
	float off_track_time = 0, off_streak = 0, stuck_ref = 0, stuck_timer = 0;
	float steer_osc = 0, last_steer = 0, speed_sum = 0;
	int ticks = 0, crashes = 0, scrapes = 0;
};

class SimCore : public godot::RefCounted {
	GDCLASS(SimCore, godot::RefCounted)

public:
	SimCore();

	void set_track(const godot::PackedVector2Array &centerline, const godot::PackedVector2Array &normals,
			const godot::PackedFloat32Array &cumulative, float length, float road_width,
			const godot::PackedVector2Array &wall_left, const godot::PackedVector2Array &wall_right);
	void set_params(const godot::Dictionary &p);
	void set_sensor_angles(const godot::PackedFloat32Array &degrees);
	void set_network_layout(const godot::PackedInt32Array &sizes, const godot::PackedInt32Array &activations);
	void set_population(int count);
	void set_genome(int index, const godot::PackedFloat32Array &params);
	void reset(godot::Vector2 position, float rotation, int active_count);
	int step(float dt, int ticks);
	void set_threads(int n) { threads = n < 1 ? 1 : n; }

	int get_population() const { return (int)cars.size(); }
	int get_parameter_count() const { return param_count; }
	int count_running() const;
	godot::PackedFloat32Array get_transforms() const; // x, y, rot, status per car
	godot::PackedInt32Array get_statuses() const;
	godot::PackedFloat32Array get_progress() const; // max_progress per car
	godot::Dictionary get_car(int index) const;
	godot::Array get_results() const;
	godot::PackedFloat32Array get_sensors(int index) const;
	godot::PackedFloat32Array get_outputs(int index) const;
	godot::PackedFloat32Array benchmark(int iterations); // [physics_us, sensors_us, nn_us] per car-tick

protected:
	static void _bind_methods();

private:
	// Track.
	std::vector<V2> center, normals;
	std::vector<float> cumul;
	float track_length = 0, road_width = 160;
	std::vector<V2> seg_a, seg_b; // Wall segments.
	float cell = 64.f;
	int grid_w = 0, grid_h = 0;
	V2 grid_origin;
	std::vector<int> cell_start, cell_items;

	// Params (defaults = car_physics.gd).
	float engine_acceleration = 560, max_forward_speed = 900, reverse_acceleration = 320, max_reverse_speed = 240;
	float brake_deceleration = 1000, handbrake_deceleration = 260;
	float rolling_resistance = 50, forward_friction = 0.08f, air_drag = 0.00015f, lateral_friction = 10;
	float wheelbase = 28, max_steer_angle = 0.6f, high_speed_steer_factor = 0.35f;
	float steer_speed = 5, steer_return_speed = 8, max_lateral_acceleration = 1500, yaw_response = 10;
	float handbrake_grip_factor = 0.15f, handbrake_yaw_boost = 1.7f, drift_slip_threshold = 0.22f;
	float sliding_grip_factor = 0.55f, drift_min_speed = 150;
	float offroad_grip = 0.55f, offroad_drag = 5, wall_friction = 0.85f, wall_restitution = 0.25f;
	float car_radius = 11.f, car_half_length = 11.f;
	float sensor_range = 600, lateral_speed_scale = 300;
	int sensor_interval = 1, decision_interval = 1;
	// Evaluation.
	float time_limit = 60, stuck_time = 3, stuck_min_progress = 60, crash_impact = 150;
	float off_track_limit = 1.5f, wrong_way_limit = 250;

	std::vector<V2> sensor_dirs;
	std::vector<int> layer_sizes, layer_acts;
	int param_count = 0, max_width = 0;

	std::vector<CarState> cars;
	std::vector<float> genomes; // population * param_count
	std::vector<float> sensors; // population * n_sensors
	std::vector<float> outputs; // population * 4
	int threads = 0;
	int tick_counter = 0;

	void build_grid();
	void step_range(int from, int to, float dt, int ticks);
	void step_car(int i, float dt, bool do_sensors, bool do_decide, std::vector<float> &buf_a, std::vector<float> &buf_b, std::vector<int> &stamp, int &stamp_id);
	void physics(CarState &c, float dt);
	void collide(CarState &c, float dt, bool &hit, float &impact);
	float raycast(V2 from, V2 dir, std::vector<int> &stamp, int &stamp_id) const;
	void think(int i, std::vector<float> &a, std::vector<float> &b);
	void update_track(CarState &c);
	float track_distance(const CarState &c) const;
	void evaluate(CarState &c, float dt);
	int closest_segment(V2 p, int hint) const;
	float dist_to_segment(V2 p, int i) const;
};

} // namespace caralgo
