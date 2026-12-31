#ifndef SUBWAY_EFFEKSEER_VFX_H
#define SUBWAY_EFFEKSEER_VFX_H

#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/variant/color.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <cstdint>
#include <memory>

namespace subway {
struct EffekseerVfxImpl;
}

class SubwayEffekseerVFX : public godot::Node {
	GDCLASS(SubwayEffekseerVFX, godot::Node)

private:
	std::unique_ptr<subway::EffekseerVfxImpl> impl;
	bool initialized = false;
	uint32_t rng_state = 0xEF4E5E31u;

	float next_rand_unit();
	float next_rand_range(float min_val, float max_val);

protected:
	static void _bind_methods();

public:
	SubwayEffekseerVFX();
	~SubwayEffekseerVFX() override;

	bool init_manager(int max_sprites = 2048);
	bool load_effect_bytes(const godot::String &name, const godot::PackedByteArray &bytes);
	int play_effect(const godot::String &name, const godot::Vector3 &pos, float scale, const godot::Color &tint, bool scroll_with_world);
	void set_effect_position(int handle, const godot::Vector3 &pos);
	void stop_effect(int handle);
	void spawn_burst(const godot::Vector3 &pos, const godot::Color &color, int count, float speed, bool scroll_with_world);
	void spawn_shockwave(const godot::Vector3 &pos, const godot::Color &color, float radius);
	void step_vfx(float dt, float scroll_speed, const godot::Vector3 &cam_pos, const godot::Vector3 &cam_dir);
	void clear_all();

	godot::PackedFloat32Array get_multimesh_buffer() const;
	int get_rendered_particle_count() const;
	int get_effekseer_instance_count() const;
	int get_effekseer_rendered_count() const;
	int get_loaded_effect_count() const;
};

#endif // SUBWAY_EFFEKSEER_VFX_H
