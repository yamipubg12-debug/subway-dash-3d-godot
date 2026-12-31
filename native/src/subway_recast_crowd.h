#ifndef SUBWAY_RECAST_CROWD_H
#define SUBWAY_RECAST_CROWD_H

#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <memory>

namespace subway {
struct RecastCrowdImpl;
}

class SubwayRecastCrowd : public godot::Node {
	GDCLASS(SubwayRecastCrowd, godot::Node)

private:
	std::unique_ptr<subway::RecastCrowdImpl> impl;

protected:
	static void _bind_methods();

public:
	SubwayRecastCrowd();
	~SubwayRecastCrowd() override;

	bool rebuild_navmesh(const godot::PackedFloat32Array &obstacle_boxes);
	void set_agent_target(int agent_idx, const godot::Vector3 &target);
	void set_agent_params(int agent_idx, float max_speed, float max_accel);
	void teleport_agent(int agent_idx, const godot::Vector3 &pos);
	void step_crowd(float dt);

	godot::Vector3 get_agent_position(int agent_idx) const;
	godot::Vector3 get_agent_velocity(int agent_idx) const;
	int get_agent_count() const;
	int get_navmesh_poly_count() const;
	float get_last_build_ms() const;
	godot::PackedVector3Array get_navmesh_debug_edges() const;
	godot::PackedVector3Array get_agent_corridor_points(int agent_idx) const;
};

#endif // SUBWAY_RECAST_CROWD_H
