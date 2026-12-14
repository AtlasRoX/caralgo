#include "sim_core.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <thread>

using namespace godot;

namespace caralgo {

static inline float clampf(float v, float a, float b) { return v < a ? a : (v > b ? b : v); }
static inline float move_toward(float v, float to, float d) {
	if (std::fabs(to - v) <= d) return to;
	return v + (to > v ? d : -d);
}
static inline float lerpf(float a, float b, float t) { return a + (b - a) * t; }
static inline float wrap_pi(float a) {
	const float TAU = 6.28318530718f;
	a = std::fmod(a + 3.14159265359f, TAU);
	if (a < 0) a += TAU;
	return a - 3.14159265359f;
}
static inline float angle_to(V2 a, V2 b) { return std::atan2(a.cross(b), a.dot(b)); }

SimCore::SimCore() {
	set_sensor_angles(PackedFloat32Array());
	unsigned hc = std::thread::hardware_concurrency();
	threads = hc > 1 ? (int)hc : 1;
}

void SimCore::_bind_methods() {
	ClassDB::bind_method(D_METHOD("set_track", "centerline", "normals", "cumulative", "length", "road_width", "wall_left", "wall_right"), &SimCore::set_track);
	ClassDB::bind_method(D_METHOD("set_params", "params"), &SimCore::set_params);
	ClassDB::bind_method(D_METHOD("set_sensor_angles", "degrees"), &SimCore::set_sensor_angles);
	ClassDB::bind_method(D_METHOD("set_network_layout", "sizes", "activations"), &SimCore::set_network_layout);
	ClassDB::bind_method(D_METHOD("set_population", "count"), &SimCore::set_population);
	ClassDB::bind_method(D_METHOD("set_genome", "index", "params"), &SimCore::set_genome);
	ClassDB::bind_method(D_METHOD("reset", "position", "rotation", "active_count"), &SimCore::reset);
	ClassDB::bind_method(D_METHOD("step", "dt", "ticks"), &SimCore::step);
	ClassDB::bind_method(D_METHOD("set_threads", "n"), &SimCore::set_threads);
	ClassDB::bind_method(D_METHOD("get_population"), &SimCore::get_population);
	ClassDB::bind_method(D_METHOD("get_parameter_count"), &SimCore::get_parameter_count);
	ClassDB::bind_method(D_METHOD("count_running"), &SimCore::count_running);
	ClassDB::bind_method(D_METHOD("get_transforms"), &SimCore::get_transforms);
	ClassDB::bind_method(D_METHOD("get_statuses"), &SimCore::get_statuses);
	ClassDB::bind_method(D_METHOD("get_progress"), &SimCore::get_progress);
	ClassDB::bind_method(D_METHOD("get_car", "index"), &SimCore::get_car);
	ClassDB::bind_method(D_METHOD("get_results"), &SimCore::get_results);
	ClassDB::bind_method(D_METHOD("get_sensors", "index"), &SimCore::get_sensors);
	ClassDB::bind_method(D_METHOD("get_outputs", "index"), &SimCore::get_outputs);
	ClassDB::bind_method(D_METHOD("benchmark", "iterations"), &SimCore::benchmark);
}

// ---------------------------------------------------------------- setup ----

void SimCore::set_track(const PackedVector2Array &cl, const PackedVector2Array &nm, const PackedFloat32Array &cu,
		float length, float width, const PackedVector2Array &wl, const PackedVector2Array &wr) {
	int n = (int)cl.size();
	center.resize(n);
	normals.resize(n);
	cumul.resize(n);
	for (int i = 0; i < n; i++) {
		center[i] = {cl[i].x, cl[i].y};
		normals[i] = {nm[i].x, nm[i].y};
		cumul[i] = cu[i];
	}
	track_length = length;
	road_width = width;
	seg_a.clear();
	seg_b.clear();
	for (const PackedVector2Array *w : {&wl, &wr}) {
		int m = (int)w->size();
		for (int i = 0; i < m; i++) {
			Vector2 a = (*w)[i], b = (*w)[(i + 1) % m];
			seg_a.push_back({a.x, a.y});
			seg_b.push_back({b.x, b.y});
		}
	}
	build_grid();
	for (CarState &c : cars) c.track_index = -1;
}

void SimCore::build_grid() {
	if (seg_a.empty()) return;
	float minx = 1e30f, miny = 1e30f, maxx = -1e30f, maxy = -1e30f;
	for (size_t i = 0; i < seg_a.size(); i++) {
		for (V2 p : {seg_a[i], seg_b[i]}) {
			minx = std::min(minx, p.x); miny = std::min(miny, p.y);
			maxx = std::max(maxx, p.x); maxy = std::max(maxy, p.y);
		}
	}
	float pad = sensor_range + 64;
	grid_origin = {minx - pad, miny - pad};
	grid_w = (int)std::ceil((maxx - minx + 2 * pad) / cell) + 1;
	grid_h = (int)std::ceil((maxy - miny + 2 * pad) / cell) + 1;
	std::vector<std::vector<int>> buckets((size_t)grid_w * grid_h);
	for (int s = 0; s < (int)seg_a.size(); s++) {
		V2 a = seg_a[s], b = seg_b[s];
		int x0 = (int)((std::min(a.x, b.x) - grid_origin.x) / cell), x1 = (int)((std::max(a.x, b.x) - grid_origin.x) / cell);
		int y0 = (int)((std::min(a.y, b.y) - grid_origin.y) / cell), y1 = (int)((std::max(a.y, b.y) - grid_origin.y) / cell);
		for (int y = y0; y <= y1; y++)
			for (int x = x0; x <= x1; x++)
				buckets[(size_t)y * grid_w + x].push_back(s);
	}
	cell_start.assign((size_t)grid_w * grid_h + 1, 0);
	cell_items.clear();
	for (size_t k = 0; k < buckets.size(); k++) {
		cell_start[k] = (int)cell_items.size();
		cell_items.insert(cell_items.end(), buckets[k].begin(), buckets[k].end());
	}
	cell_start[buckets.size()] = (int)cell_items.size();
}

void SimCore::set_params(const Dictionary &p) {
#define P(name) if (p.has(#name)) name = (float)(double)p[#name];
	P(engine_acceleration) P(max_forward_speed) P(reverse_acceleration) P(max_reverse_speed)
	P(brake_deceleration) P(handbrake_deceleration) P(rolling_resistance) P(forward_friction)
	P(air_drag) P(lateral_friction) P(wheelbase) P(max_steer_angle) P(high_speed_steer_factor)
	P(steer_speed) P(steer_return_speed) P(max_lateral_acceleration) P(yaw_response)
	P(handbrake_grip_factor) P(handbrake_yaw_boost) P(drift_slip_threshold) P(sliding_grip_factor)
	P(drift_min_speed) P(offroad_grip) P(offroad_drag) P(wall_friction) P(wall_restitution)
	P(sensor_range) P(lateral_speed_scale) P(time_limit) P(stuck_time) P(stuck_min_progress)
	P(crash_impact) P(off_track_limit) P(wrong_way_limit)
#undef P
	if (p.has("sensor_interval")) sensor_interval = std::max(1, (int)p["sensor_interval"]);
	if (p.has("decision_interval")) decision_interval = std::max(1, (int)p["decision_interval"]);
	build_grid();
}

void SimCore::set_sensor_angles(const PackedFloat32Array &deg) {
	sensor_dirs.clear();
	if (deg.size() == 0) {
		for (float d : {0.f, -20.f, 20.f, -45.f, 45.f, -90.f, 90.f, -140.f, 140.f})
			sensor_dirs.push_back({std::cos(d * 0.0174532925f), std::sin(d * 0.0174532925f)});
	} else {
		for (int i = 0; i < deg.size(); i++)
			sensor_dirs.push_back({std::cos(deg[i] * 0.0174532925f), std::sin(deg[i] * 0.0174532925f)});
	}
	sensors.assign(cars.size() * sensor_dirs.size(), 1.f);
}

void SimCore::set_network_layout(const PackedInt32Array &sizes, const PackedInt32Array &acts) {
	layer_sizes.assign(sizes.ptr(), sizes.ptr() + sizes.size());
	layer_acts.assign(acts.ptr(), acts.ptr() + acts.size());
	param_count = 0;
	max_width = 0;
	for (size_t l = 0; l + 1 < layer_sizes.size(); l++)
		param_count += layer_sizes[l] * layer_sizes[l + 1] + layer_sizes[l + 1];
	for (int s : layer_sizes) max_width = std::max(max_width, s);
	genomes.assign(cars.size() * (size_t)param_count, 0.f);
}

void SimCore::set_population(int count) {
	cars.assign(std::max(0, count), CarState());
	genomes.assign(cars.size() * (size_t)param_count, 0.f);
	sensors.assign(cars.size() * sensor_dirs.size(), 1.f);
	outputs.assign(cars.size() * 4, 0.f);
}

void SimCore::set_genome(int index, const PackedFloat32Array &params) {
	ERR_FAIL_INDEX(index, (int)cars.size());
	ERR_FAIL_COND_MSG(params.size() != param_count, "Genome size does not match network layout.");
	std::copy(params.ptr(), params.ptr() + param_count, genomes.begin() + (size_t)index * param_count);
}

void SimCore::reset(Vector2 position, float rotation, int active_count) {
	tick_counter = 0;
	for (int i = 0; i < (int)cars.size(); i++) {
		CarState c;
		c.pos = {position.x, position.y};
		c.rot = rotation;
		c.status = i < active_count ? RUNNING : PARKED;
		cars[i] = c;
		update_track(cars[i]);
		cars[i].last_s = track_distance(cars[i]);
	}
	std::fill(sensors.begin(), sensors.end(), 1.f);
	std::fill(outputs.begin(), outputs.end(), 0.f);
}

// ----------------------------------------------------------------- step ----

int SimCore::step(float dt, int ticks) {
	int n = (int)cars.size();
	if (n == 0 || center.empty() || param_count == 0) return 0;
	int t = std::min(threads, std::max(1, n / 16));
	if (t <= 1) {
		step_range(0, n, dt, ticks);
	} else {
		std::vector<std::thread> pool;
		int chunk = (n + t - 1) / t;
		for (int k = 0; k < t; k++) {
			int a = k * chunk, b = std::min(n, a + chunk);
			if (a < b) pool.emplace_back(&SimCore::step_range, this, a, b, dt, ticks);
		}
		for (auto &th : pool) th.join();
	}
	tick_counter += ticks;
	return count_running();
}

void SimCore::step_range(int from, int to, float dt, int ticks) {
	std::vector<float> a(max_width + 4), b(max_width + 4);
	std::vector<int> stamp(seg_a.size(), 0);
	int stamp_id = 0;
	for (int k = 0; k < ticks; k++) {
		int tick = tick_counter + k;
		bool do_sensors = tick % sensor_interval == 0;
		bool do_decide = tick % decision_interval == 0;
		for (int i = from; i < to; i++)
			if (cars[i].status == RUNNING) step_car(i, dt, do_sensors, do_decide, a, b, stamp, stamp_id);
	}
}

void SimCore::step_car(int i, float dt, bool do_sensors, bool do_decide, std::vector<float> &ba, std::vector<float> &bb, std::vector<int> &stamp, int &stamp_id) {
	CarState &c = cars[i];
	// Sensors (car_sensors.gd).
	if (do_sensors) {
		int ns = (int)sensor_dirs.size();
		float cs = std::cos(c.rot), sn = std::sin(c.rot);
		for (int s = 0; s < ns; s++) {
			V2 d = sensor_dirs[s];
			V2 wd = {d.x * cs - d.y * sn, d.x * sn + d.y * cs};
			sensors[(size_t)i * ns + s] = raycast(c.pos, wd, stamp, stamp_id) / sensor_range;
		}
	}
	// Network (ai_controller.gd).
	if (do_decide) think(i, ba, bb);
	// Physics (car_physics.gd + car.gd).
	physics(c, dt);
	bool hit = false;
	float impact = 0;
	collide(c, dt, hit, impact);
	update_track(c);
	if (hit && c.status == RUNNING) {
		if (impact >= crash_impact) { c.crashes++; c.status = CRASHED; }
		else c.scrapes++;
	}
	if (c.status == RUNNING) evaluate(c, dt);
}

void SimCore::think(int i, std::vector<float> &a, std::vector<float> &b) {
	CarState &c = cars[i];
	int ns = (int)sensor_dirs.size();
	int nin = layer_sizes[0];
	for (int k = 0; k < nin; k++) a[k] = 0.f;
	int m = std::min(ns, nin - 2);
	for (int k = 0; k < m; k++) a[k] = sensors[(size_t)i * ns + k];
	a[nin - 2] = clampf(c.vf / max_forward_speed, -1.f, 1.f);
	a[nin - 1] = clampf(c.vl / lateral_speed_scale, -1.f, 1.f);
	const float *w = genomes.data() + (size_t)i * param_count;
	float *in = a.data(), *out = b.data();
	for (size_t l = 0; l + 1 < layer_sizes.size(); l++) {
		int ni = layer_sizes[l], no = layer_sizes[l + 1];
		const float *bias = w + (size_t)ni * no;
		int act = l < layer_acts.size() ? layer_acts[l] : 1;
		for (int o = 0; o < no; o++) {
			float sum = bias[o];
			const float *row = w + (size_t)o * ni;
			for (int k = 0; k < ni; k++) sum += row[k] * in[k];
			switch (act) {
				case 1: sum = std::tanh(sum); break;
				case 2: sum = 1.f / (1.f + std::exp(-sum)); break;
				case 3: sum = sum > 0 ? sum : 0; break;
				default: break;
			}
			out[o] = sum;
		}
		w = bias + no;
		std::swap(in, out);
	}
	float *o = outputs.data() + (size_t)i * 4;
	for (int k = 0; k < 4; k++) o[k] = in[k];
	c.c_steer = clampf(in[0], -1, 1);
	c.c_throttle = clampf((in[1] + 1.f) * 0.5f, 0, 1);
	c.c_brake = clampf(in[2], 0, 1);
	c.c_handbrake = clampf(in[3], 0, 1);
}

void SimCore::physics(CarState &s, float dt) {
	float grip_s = s.off_track ? offroad_grip : 1.f;
	float drag_s = s.off_track ? offroad_drag : 1.f;
	float steer_rate = std::fabs(s.c_steer) > std::fabs(s.steer) ? steer_speed : steer_return_speed;
	s.steer = move_toward(s.steer, s.c_steer, steer_rate * dt);
	V2 fwd = {std::cos(s.rot), std::sin(s.rot)};
	V2 right = {-fwd.y, fwd.x};
	float vf = s.vel.dot(fwd), vl = s.vel.dot(right);
	float accel = 0;
	if (s.c_throttle > 0) {
		if (vf < -5) accel = brake_deceleration * s.c_throttle;
		else { float r = clampf(vf / max_forward_speed, 0, 1); accel = engine_acceleration * s.c_throttle * (1 - r * r); }
	} else if (s.c_throttle < 0) {
		if (vf > 5) accel = brake_deceleration * s.c_throttle;
		else { float r = clampf(-vf / max_reverse_speed, 0, 1); accel = reverse_acceleration * s.c_throttle * (1 - r * r); }
	}
	vf += accel * dt;
	float resist = (rolling_resistance + std::fabs(vf) * forward_friction) * drag_s + vf * vf * air_drag
			+ brake_deceleration * s.c_brake + handbrake_deceleration * s.c_handbrake;
	vf = move_toward(vf, 0, resist * dt);
	vf = clampf(vf, -max_reverse_speed, max_forward_speed);
	float speed = std::sqrt(vf * vf + vl * vl);
	float slip = std::atan2(std::fabs(vl), std::max(std::fabs(vf), 1.f));
	float grip = lateral_friction * grip_s * lerpf(1, handbrake_grip_factor, s.c_handbrake);
	if (slip > drift_slip_threshold && speed > drift_min_speed) grip *= sliding_grip_factor;
	vl *= std::exp(-grip * dt);
	float ratio = clampf(std::fabs(vf) / max_forward_speed, 0, 1);
	float angle = s.steer * max_steer_angle * lerpf(1, high_speed_steer_factor, ratio);
	float target = vf / wheelbase * std::tan(angle);
	float limit = max_lateral_acceleration * grip_s / std::max(std::fabs(vf), 1.f);
	float boost = lerpf(1, handbrake_yaw_boost, s.c_handbrake);
	target = clampf(target * boost, -limit * boost, limit * boost);
	s.ang_vel = lerpf(s.ang_vel, target, 1 - std::exp(-yaw_response * dt));
	s.rot = wrap_pi(s.rot + s.ang_vel * dt);
	s.vel = fwd * vf + right * vl;
	s.vf = vf;
	s.vl = vl;
	s.slip = slip;
	s.drift = clampf((slip - 0.08f) / 0.5f, 0, 1) * clampf((speed - 80) / 200, 0, 1);
}

// Car body = 3 circles along its axis. Sub-stepped so it cannot tunnel.
void SimCore::collide(CarState &c, float dt, bool &hit, float &impact) {
	V2 move = c.vel * dt;
	float dist = std::sqrt(move.len_sq());
	int sub = std::max(1, (int)std::ceil(dist / (car_radius * 0.6f)));
	V2 step = move * (1.f / sub);
	V2 fwd = {std::cos(c.rot), std::sin(c.rot)};
	for (int k = 0; k < sub; k++) {
		c.pos = c.pos + step;
		for (int iter = 0; iter < 2; iter++) {
			bool any = false;
			for (float off : {-car_half_length, 0.f, car_half_length}) {
				V2 p = c.pos + fwd * off;
				int cx = (int)((p.x - grid_origin.x) / cell), cy = (int)((p.y - grid_origin.y) / cell);
				for (int y = cy - 1; y <= cy + 1; y++) {
					for (int x = cx - 1; x <= cx + 1; x++) {
						if (x < 0 || y < 0 || x >= grid_w || y >= grid_h) continue;
						size_t cid = (size_t)y * grid_w + x;
						for (int q = cell_start[cid]; q < cell_start[cid + 1]; q++) {
							int sidx = cell_items[q];
							V2 a = seg_a[sidx], ab = seg_b[sidx] - a;
							float l2 = ab.len_sq();
							float t = l2 > 0 ? clampf((p - a).dot(ab) / l2, 0, 1) : 0;
							V2 d = p - (a + ab * t);
							float d2 = d.len_sq();
							if (d2 >= car_radius * car_radius || d2 < 1e-8f) continue;
							float dl = std::sqrt(d2);
							V2 nrm = d * (1.f / dl);
							c.pos = c.pos + nrm * (car_radius - dl);
							p = p + nrm * (car_radius - dl);
							float vn = c.vel.dot(nrm);
							if (vn < 0) {
								impact = std::max(impact, -vn);
								V2 tang = c.vel - nrm * vn;
								c.vel = tang * wall_friction + nrm * (-vn * wall_restitution);
								step = c.vel * dt * (1.f / sub);
							}
							hit = true;
							any = true;
						}
					}
				}
			}
			if (!any) break;
		}
	}
	if (hit) c.ang_vel *= 0.5f;
}

// Amanatides-Woo grid traversal; returns hit distance (or sensor_range).
float SimCore::raycast(V2 o, V2 d, std::vector<int> &stamp, int &stamp_id) const {
	if (++stamp_id == 0x7fffffff) { std::fill(stamp.begin(), stamp.end(), 0); stamp_id = 1; }
	float best = sensor_range;
	int x = (int)std::floor((o.x - grid_origin.x) / cell), y = (int)std::floor((o.y - grid_origin.y) / cell);
	int sx = d.x > 0 ? 1 : -1, sy = d.y > 0 ? 1 : -1;
	float tdx = d.x != 0 ? std::fabs(cell / d.x) : 1e30f, tdy = d.y != 0 ? std::fabs(cell / d.y) : 1e30f;
	float bx = grid_origin.x + (x + (sx > 0 ? 1 : 0)) * cell, by = grid_origin.y + (y + (sy > 0 ? 1 : 0)) * cell;
	float tmx = d.x != 0 ? (bx - o.x) / d.x : 1e30f, tmy = d.y != 0 ? (by - o.y) / d.y : 1e30f;
	float t_cell = 0;
	while (t_cell <= best) {
		if (x < 0 || y < 0 || x >= grid_w || y >= grid_h) break;
		size_t cid = (size_t)y * grid_w + x;
		for (int q = cell_start[cid]; q < cell_start[cid + 1]; q++) {
			int s = cell_items[q];
			if (stamp[s] == stamp_id) continue;
			stamp[s] = stamp_id;
			V2 a = seg_a[s], e = seg_b[s] - a;
			float den = d.cross(e);
			if (std::fabs(den) < 1e-9f) continue;
			V2 ao = a - o;
			float t = ao.cross(e) / den, u = ao.cross(d) / den;
			if (t >= 0 && u >= 0 && u <= 1 && t < best) best = t;
		}
		if (tmx < tmy) { t_cell = tmx; tmx += tdx; x += sx; }
		else { t_cell = tmy; tmy += tdy; y += sy; }
	}
	return best;
}

// --------------------------------------------------------------- track -----

float SimCore::dist_to_segment(V2 p, int i) const {
	int n = (int)center.size();
	V2 a = center[i], ab = center[(i + 1) % n] - a;
	float l2 = ab.len_sq();
	float t = l2 > 0 ? clampf((p - a).dot(ab) / l2, 0, 1) : 0;
	V2 d = p - (a + ab * t);
	return std::sqrt(d.len_sq());
}

int SimCore::closest_segment(V2 p, int hint) const {
	int n = (int)center.size();
	int best = 0;
	float bd = 1e30f;
	if (hint >= 0 && hint < n) {
		for (int k = -8; k <= 8; k++) {
			int i = ((hint + k) % n + n) % n;
			float d = dist_to_segment(p, i);
			if (d < bd) { bd = d; best = i; }
		}
		if (bd <= road_width * 2) return best;
	}
	bd = 1e30f;
	for (int i = 0; i < n; i++) {
		float d = dist_to_segment(p, i);
		if (d < bd) { bd = d; best = i; }
	}
	return best;
}

void SimCore::update_track(CarState &c) {
	if (center.empty()) return;
	c.track_index = closest_segment(c.pos, c.track_index);
	c.off_track = dist_to_segment(c.pos, c.track_index) > road_width * 0.5f;
}

float SimCore::track_distance(const CarState &c) const {
	int n = (int)center.size();
	int i = c.track_index < 0 ? 0 : c.track_index;
	V2 a = center[i], ab = center[(i + 1) % n] - a;
	float l2 = ab.len_sq();
	float t = l2 > 0 ? clampf((c.pos - a).dot(ab) / l2, 0, 1) : 0;
	return cumul[i] + t * std::sqrt(l2);
}

void SimCore::evaluate(CarState &c, float dt) {
	c.time += dt;
	c.ticks++;
	float s = track_distance(c);
	float delta = s - c.last_s;
	if (delta > track_length * 0.5f) delta -= track_length;
	else if (delta < -track_length * 0.5f) delta += track_length;
	c.last_s = s;
	c.progress += delta;
	c.max_progress = std::max(c.max_progress, c.progress);
	c.speed_sum += std::sqrt(c.vel.len_sq());
	c.steer_osc += std::fabs(c.c_steer - c.last_steer);
	c.last_steer = c.c_steer;
	if (c.off_track) { c.off_track_time += dt; c.off_streak += dt; }
	else c.off_streak = 0;
	if (c.max_progress >= c.stuck_ref + stuck_min_progress) { c.stuck_ref = c.max_progress; c.stuck_timer = 0; }
	else c.stuck_timer += dt;
	if (c.progress >= track_length) { c.status = FINISHED; c.lap_time = c.time; }
	else if (c.off_streak > off_track_limit) c.status = OFF_TRACK;
	else if (c.max_progress - c.progress > wrong_way_limit) c.status = WRONG_WAY;
	else if (c.stuck_timer > stuck_time) c.status = STUCK;
	else if (c.time >= time_limit) c.status = TIMEOUT;
}

// -------------------------------------------------------------- queries ----

int SimCore::count_running() const {
	int k = 0;
	for (const CarState &c : cars) k += c.status == RUNNING;
	return k;
}

PackedFloat32Array SimCore::get_transforms() const {
	PackedFloat32Array out;
	out.resize(cars.size() * 4);
	float *w = out.ptrw();
	for (size_t i = 0; i < cars.size(); i++) {
		w[i * 4] = cars[i].pos.x; w[i * 4 + 1] = cars[i].pos.y;
		w[i * 4 + 2] = cars[i].rot; w[i * 4 + 3] = (float)cars[i].status;
	}
	return out;
}

PackedInt32Array SimCore::get_statuses() const {
	PackedInt32Array out;
	out.resize(cars.size());
	for (size_t i = 0; i < cars.size(); i++) out.set(i, cars[i].status);
	return out;
}

PackedFloat32Array SimCore::get_progress() const {
	PackedFloat32Array out;
	out.resize(cars.size());
	for (size_t i = 0; i < cars.size(); i++) out.set(i, cars[i].max_progress);
	return out;
}

Dictionary SimCore::get_car(int i) const {
	Dictionary d;
	ERR_FAIL_INDEX_V(i, (int)cars.size(), d);
	const CarState &c = cars[i];
	d["position"] = Vector2(c.pos.x, c.pos.y);
	d["rotation"] = c.rot;
	d["speed"] = std::sqrt(c.vel.len_sq());
	d["forward_speed"] = c.vf; d["lateral_speed"] = c.vl; d["drift"] = c.drift;
	d["steering"] = c.c_steer; d["throttle"] = c.c_throttle; d["brake"] = c.c_brake; d["handbrake"] = c.c_handbrake;
	d["off_track"] = c.off_track; d["track_index"] = c.track_index;
	d["status"] = c.status; d["progress"] = c.progress; d["max_progress"] = c.max_progress;
	d["time"] = c.time; d["lap_time"] = c.lap_time; d["off_track_time"] = c.off_track_time;
	d["crashes"] = c.crashes; d["scrapes"] = c.scrapes; d["steer_osc"] = c.steer_osc;
	d["avg_speed"] = c.ticks > 0 ? c.speed_sum / c.ticks : 0.f;
	d["length"] = track_length;
	return d;
}

Array SimCore::get_results() const {
	Array out;
	for (int i = 0; i < (int)cars.size(); i++) out.push_back(get_car(i));
	return out;
}

PackedFloat32Array SimCore::get_sensors(int i) const {
	PackedFloat32Array out;
	int ns = (int)sensor_dirs.size();
	ERR_FAIL_INDEX_V(i, (int)cars.size(), out);
	out.resize(ns);
	for (int s = 0; s < ns; s++) out.set(s, sensors[(size_t)i * ns + s]);
	return out;
}

PackedFloat32Array SimCore::get_outputs(int i) const {
	PackedFloat32Array out;
	ERR_FAIL_INDEX_V(i, (int)cars.size(), out);
	out.resize(4);
	for (int k = 0; k < 4; k++) out.set(k, outputs[(size_t)i * 4 + k]);
	return out;
}

// Single-thread micro-benchmark on car 0's state copy: [physics, sensors, nn] us.
PackedFloat32Array SimCore::benchmark(int iterations) {
	PackedFloat32Array out;
	out.resize(3);
	if (cars.empty() || center.empty() || param_count == 0) return out;
	using clk = std::chrono::high_resolution_clock;
	std::vector<float> a(max_width + 4), b(max_width + 4);
	std::vector<int> stamp(seg_a.size(), 0);
	int stamp_id = 0;
	CarState saved = cars[0];
	auto t0 = clk::now();
	for (int k = 0; k < iterations; k++) {
		physics(cars[0], 1.f / 60);
		bool h = false; float im = 0;
		collide(cars[0], 1.f / 60, h, im);
		update_track(cars[0]);
	}
	auto t1 = clk::now();
	float sink = 0;
	for (int k = 0; k < iterations; k++)
		for (V2 d : sensor_dirs) sink += raycast(cars[0].pos, d, stamp, stamp_id);
	auto t2 = clk::now();
	for (int k = 0; k < iterations; k++) think(0, a, b);
	auto t3 = clk::now();
	cars[0] = saved;
	auto us = [&](auto x, auto y) { return (float)std::chrono::duration<double, std::micro>(y - x).count() / iterations; };
	out.set(0, us(t0, t1));
	out.set(1, us(t1, t2) + sink * 0.f);
	out.set(2, us(t2, t3));
	return out;
}

} // namespace caralgo
