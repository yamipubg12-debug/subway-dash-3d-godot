#ifndef SUBWAY_JOLT_SIM_H
#define SUBWAY_JOLT_SIM_H

#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/variant/color.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <cstdint>
#include <memory>
#include <vector>

namespace subway {
struct JoltSimImpl;
}

class SubwayJoltSim : public godot::Node {
	GDCLASS(SubwayJoltSim, godot::Node)

private:
	std::unique_ptr<subway::JoltSimImpl> impl;
	bool initialized = false;
	float last_step_ms = 0.0f;
	uint32_t rng_state = 0x5EED1234u;

	float next_rand_unit();
	float next_rand_range(float min_val, float max_val);

protected:
	static void _bind_methods();

public:
	SubwayJoltSim();
	~SubwayJoltSim() override;

	bool init_world();
	void step_world(float dt, float scroll_speed);
	void spawn_voxel_debris(const godot::Vector3 &origin, int count, const godot::Color &base_color, const godot::Vector3 &impact_velocity);
	void spawn_impact_burst(const godot::Vector3 &origin, int count, const godot::Color &base_color);
	void sync_obstacle_boxes(const godot::PackedFloat32Array &boxes);
	void clear_debris();

	godot::PackedFloat32Array get_debris_multimesh_buffer() const;
	int get_active_debris_count() const;
	int get_total_body_count() const;
	float get_last_step_ms() const;
	godot::String get_jolt_version() const;
};

#endif // SUBWAY_JOLT_SIM_H
