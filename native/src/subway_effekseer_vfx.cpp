#include "subway_effekseer_vfx.h"

#include <Effekseer.h>
#include <Effekseer/Effekseer.MaterialLoader.h>
#include <Effekseer/Effekseer.TextureLoader.h>
#include <Effekseer/Renderer/Effekseer.RibbonRenderer.h>
#include <Effekseer/Renderer/Effekseer.RingRenderer.h>
#include <Effekseer/Renderer/Effekseer.SpriteRenderer.h>

#include <godot_cpp/core/class_db.hpp>

#include <algorithm>
#include <cmath>
#include <string>
#include <unordered_map>
#include <vector>

using namespace godot;

namespace subway {

struct RenderedParticle {
	Vector3 pos;
	float scale = 0.25f;
	Color color = Color(1.0f, 1.0f, 1.0f, 1.0f);
};

struct SparkParticle {
	Vector3 pos;
	Vector3 vel;
	float age = 0.0f;
	float max_age = 0.6f;
	float base_scale = 0.22f;
	Color color;
	bool scroll_with_world = true;
	bool gravity = true;
};

struct ActiveEffekseerHandle {
	Effekseer::Handle handle = -1;
	Vector3 pos;
	bool scroll_with_world = true;
};

class SubwayNoopTextureLoader final : public Effekseer::TextureLoader {
public:
	Effekseer::TextureRef Load(const char16_t *, Effekseer::TextureType) override {
		return nullptr;
	}
	Effekseer::TextureRef Load(const void *, int32_t, Effekseer::TextureType, bool) override {
		return nullptr;
	}
	void Unload(Effekseer::TextureRef) override {}
};

class SubwayNoopMaterialLoader final : public Effekseer::MaterialLoader {
public:
	Effekseer::MaterialRef Load(const char16_t *) override {
		return nullptr;
	}
	Effekseer::MaterialRef Load(const void *, int32_t, Effekseer::MaterialFileType) override {
		return nullptr;
	}
	void Unload(Effekseer::MaterialRef) override {}
};

class SubwaySpriteCollector final : public Effekseer::SpriteRenderer {
public:
	std::vector<RenderedParticle> *sink = nullptr;

	void Rendering(const NodeParameter &parameter, const InstanceParameter &instanceParameter, void *) override {
		if (!sink || sink->size() >= 1800) {
			return;
		}
		Effekseer::SIMD::Vec3f t = instanceParameter.SRTMatrix43.GetTranslation();
		Effekseer::SIMD::Vec3f s = instanceParameter.SRTMatrix43.GetScale();
		float dx = std::fabs(instanceParameter.Positions[1].GetX() - instanceParameter.Positions[0].GetX());
		float dy = std::fabs(instanceParameter.Positions[2].GetY() - instanceParameter.Positions[0].GetY());
		float base_sz = std::max(0.12f, std::max(dx, dy));
		float avg_scale = std::max(0.08f, (std::fabs(s.GetX()) + std::fabs(s.GetY()) + std::fabs(s.GetZ())) / 3.0f);
		float sz = std::clamp(base_sz * avg_scale * parameter.Maginification * 0.45f, 0.08f, 1.35f);

		const Effekseer::Color &c = instanceParameter.AllColor;
		float a = static_cast<float>(c.A) / 255.0f;
		if (a <= 0.02f) {
			return;
		}

		RenderedParticle rp;
		rp.pos = Vector3(t.GetX(), t.GetY(), t.GetZ());
		rp.scale = sz;
		rp.color = Color(
				static_cast<float>(c.R) / 255.0f,
				static_cast<float>(c.G) / 255.0f,
				static_cast<float>(c.B) / 255.0f,
				a);
		sink->push_back(rp);
	}
};

class SubwayRingCollector final : public Effekseer::RingRenderer {
public:
	std::vector<RenderedParticle> *sink = nullptr;

	void Rendering(const NodeParameter &parameter, const InstanceParameter &instanceParameter, void *) override {
		if (!sink || sink->size() >= 1800) {
			return;
		}
		Effekseer::SIMD::Vec3f center = instanceParameter.SRTMatrix43.GetTranslation();
		Effekseer::SIMD::Vec3f s = instanceParameter.SRTMatrix43.GetScale();
		float r = std::clamp(instanceParameter.OuterLocation.GetX() * std::max(0.2f, std::fabs(s.GetX())) * parameter.Maginification, 0.25f, 2.8f);
		const Effekseer::Color &c = instanceParameter.CenterColor;
		float a = static_cast<float>(c.A) / 255.0f;
		if (a <= 0.02f) {
			return;
		}

		constexpr int RING_DOTS = 10;
		for (int i = 0; i < RING_DOTS && sink->size() < 1800; ++i) {
			float ang = (6.2831853f * static_cast<float>(i)) / static_cast<float>(RING_DOTS);
			RenderedParticle rp;
			rp.pos = Vector3(center.GetX() + std::cos(ang) * r, center.GetY() + 0.1f, center.GetZ() + std::sin(ang) * r);
			rp.scale = std::clamp(r * 0.28f, 0.12f, 0.55f);
			rp.color = Color(
					static_cast<float>(c.R) / 255.0f,
					static_cast<float>(c.G) / 255.0f,
					static_cast<float>(c.B) / 255.0f,
					a);
			sink->push_back(rp);
		}
	}
};

class SubwayRibbonCollector final : public Effekseer::RibbonRenderer {
public:
	std::vector<RenderedParticle> *sink = nullptr;

	void Rendering(const NodeParameter &parameter, const InstanceParameter &instanceParameter, void *) override {
		if (!sink || sink->size() >= 1800) {
			return;
		}
		Effekseer::SIMD::Vec3f t = instanceParameter.SRTMatrix43.GetTranslation();
		const Effekseer::Color &c = instanceParameter.AllColor;
		float a = static_cast<float>(c.A) / 255.0f;
		if (a <= 0.02f) {
			return;
		}
		RenderedParticle rp;
		rp.pos = Vector3(t.GetX(), t.GetY(), t.GetZ());
		rp.scale = std::clamp(parameter.Maginification * 0.28f, 0.1f, 0.65f);
		rp.color = Color(
				static_cast<float>(c.R) / 255.0f,
				static_cast<float>(c.G) / 255.0f,
				static_cast<float>(c.B) / 255.0f,
				a);
		sink->push_back(rp);
	}
};

struct EffekseerVfxImpl {
	static constexpr size_t MAX_SPARKS = 640;

	Effekseer::ManagerRef manager;
	Effekseer::RefPtr<SubwaySpriteCollector> sprite_renderer;
	Effekseer::RefPtr<SubwayRingCollector> ring_renderer;
	Effekseer::RefPtr<SubwayRibbonCollector> ribbon_renderer;

	std::unordered_map<std::string, Effekseer::EffectRef> effects;
	std::vector<ActiveEffekseerHandle> active_handles;
	std::vector<SparkParticle> sparks;
	std::vector<RenderedParticle> frame_particles;
	int effekseer_rendered_count = 0;
};

} // namespace subway

SubwayEffekseerVFX::SubwayEffekseerVFX() :
		impl(std::make_unique<subway::EffekseerVfxImpl>()) {
}

SubwayEffekseerVFX::~SubwayEffekseerVFX() {
	if (impl && impl->manager != nullptr) {
		impl->manager->StopAllEffects();
		impl->effects.clear();
		impl->manager.Reset();
	}
}

float SubwayEffekseerVFX::next_rand_unit() {
	rng_state = rng_state * 1664525u + 1013904223u;
	return static_cast<float>((rng_state >> 8) & 0x00FFFFFFu) / static_cast<float>(0x01000000u);
}

float SubwayEffekseerVFX::next_rand_range(float min_val, float max_val) {
	return min_val + (max_val - min_val) * next_rand_unit();
}

bool SubwayEffekseerVFX::init_manager(int max_sprites) {
	if (initialized && impl->manager != nullptr) {
		return true;
	}

	max_sprites = std::clamp(max_sprites, 256, 8192);
	impl->manager = Effekseer::Manager::Create(max_sprites);
	if (impl->manager == nullptr) {
		return false;
	}

	impl->manager->SetCoordinateSystem(Effekseer::CoordinateSystem::RH);

	impl->sprite_renderer = Effekseer::MakeRefPtr<subway::SubwaySpriteCollector>();
	impl->sprite_renderer->sink = &impl->frame_particles;
	impl->ring_renderer = Effekseer::MakeRefPtr<subway::SubwayRingCollector>();
	impl->ring_renderer->sink = &impl->frame_particles;
	impl->ribbon_renderer = Effekseer::MakeRefPtr<subway::SubwayRibbonCollector>();
	impl->ribbon_renderer->sink = &impl->frame_particles;

	impl->manager->SetSpriteRenderer(impl->sprite_renderer);
	impl->manager->SetRingRenderer(impl->ring_renderer);
	impl->manager->SetRibbonRenderer(impl->ribbon_renderer);
	impl->manager->SetTextureLoader(Effekseer::MakeRefPtr<subway::SubwayNoopTextureLoader>());
	impl->manager->SetMaterialLoader(Effekseer::MakeRefPtr<subway::SubwayNoopMaterialLoader>());

	impl->frame_particles.reserve(1024);
	impl->sparks.reserve(subway::EffekseerVfxImpl::MAX_SPARKS);

	initialized = true;
	return true;
}

bool SubwayEffekseerVFX::load_effect_bytes(const String &name, const PackedByteArray &bytes) {
	if (!initialized && !init_manager(2048)) {
		return false;
	}
	if (bytes.is_empty()) {
		return false;
	}

	Effekseer::EffectRef effect = Effekseer::Effect::Create(
			impl->manager,
			bytes.ptr(),
			static_cast<int32_t>(bytes.size()),
			1.0f);
	if (effect == nullptr) {
		return false;
	}

	std::string key(name.utf8().get_data());
	impl->effects[key] = effect;
	return true;
}

int SubwayEffekseerVFX::play_effect(const String &name, const Vector3 &pos, float scale, const Color &tint, bool scroll_with_world) {
	if (!initialized && !init_manager(2048)) {
		return -1;
	}
	std::string key(name.utf8().get_data());
	auto it = impl->effects.find(key);
	if (it == impl->effects.end() || it->second == nullptr) {
		return -1;
	}

	Effekseer::Handle h = impl->manager->Play(it->second, pos.x, pos.y, pos.z);
	if (h < 0) {
		return -1;
	}

	float clamped_scale = std::clamp(scale, 0.05f, 8.0f);
	impl->manager->SetScale(h, clamped_scale, clamped_scale, clamped_scale);
	Effekseer::Color efk_col(
			static_cast<uint8_t>(std::clamp(tint.r, 0.0f, 1.0f) * 255.0f),
			static_cast<uint8_t>(std::clamp(tint.g, 0.0f, 1.0f) * 255.0f),
			static_cast<uint8_t>(std::clamp(tint.b, 0.0f, 1.0f) * 255.0f),
			static_cast<uint8_t>(std::clamp(tint.a, 0.0f, 1.0f) * 255.0f));
	impl->manager->SetAllColor(h, efk_col);

	subway::ActiveEffekseerHandle entry;
	entry.handle = h;
	entry.pos = pos;
	entry.scroll_with_world = scroll_with_world;
	impl->active_handles.push_back(entry);

	return static_cast<int>(h);
}

void SubwayEffekseerVFX::set_effect_position(int handle, const Vector3 &pos) {
	if (!initialized || handle < 0) {
		return;
	}
	Effekseer::Handle h = static_cast<Effekseer::Handle>(handle);
	if (impl->manager->Exists(h)) {
		impl->manager->SetLocation(h, pos.x, pos.y, pos.z);
	}
	for (auto &e : impl->active_handles) {
		if (e.handle == h) {
			e.pos = pos;
			break;
		}
	}
}

void SubwayEffekseerVFX::stop_effect(int handle) {
	if (!initialized || handle < 0) {
		return;
	}
	Effekseer::Handle h = static_cast<Effekseer::Handle>(handle);
	if (impl->manager->Exists(h)) {
		impl->manager->StopEffect(h);
	}
}

void SubwayEffekseerVFX::spawn_burst(const Vector3 &pos, const Color &color, int count, float speed, bool scroll_with_world) {
	if (!initialized && !init_manager(2048)) {
		return;
	}
	count = std::clamp(count, 1, 64);
	for (int i = 0; i < count; ++i) {
		if (impl->sparks.size() >= subway::EffekseerVfxImpl::MAX_SPARKS) {
			impl->sparks.erase(impl->sparks.begin());
		}
		float theta = next_rand_range(0.0f, 6.2831853f);
		float phi = next_rand_range(-0.35f, 1.25f);
		float spd = speed * next_rand_range(0.45f, 1.15f);

		subway::SparkParticle sp;
		sp.pos = pos + Vector3(next_rand_range(-0.18f, 0.18f), next_rand_range(-0.12f, 0.22f), next_rand_range(-0.18f, 0.18f));
		sp.vel = Vector3(std::cos(theta) * std::cos(phi) * spd, std::sin(phi) * spd + speed * 0.25f, std::sin(theta) * std::cos(phi) * spd);
		sp.age = 0.0f;
		sp.max_age = next_rand_range(0.32f, 0.72f);
		sp.base_scale = next_rand_range(0.14f, 0.34f);
		sp.color = color;
		sp.scroll_with_world = scroll_with_world;
		sp.gravity = true;
		impl->sparks.push_back(sp);
	}
}

void SubwayEffekseerVFX::spawn_shockwave(const Vector3 &pos, const Color &color, float radius) {
	if (!initialized && !init_manager(2048)) {
		return;
	}
	constexpr int RING_COUNT = 22;
	float spd = std::max(3.5f, radius * 3.2f);
	for (int i = 0; i < RING_COUNT; ++i) {
		if (impl->sparks.size() >= subway::EffekseerVfxImpl::MAX_SPARKS) {
			impl->sparks.erase(impl->sparks.begin());
		}
		float ang = (6.2831853f * static_cast<float>(i)) / static_cast<float>(RING_COUNT);
		subway::SparkParticle sp;
		sp.pos = pos + Vector3(std::cos(ang) * 0.35f, 0.55f, std::sin(ang) * 0.35f);
		sp.vel = Vector3(std::cos(ang) * spd, 1.2f, std::sin(ang) * spd);
		sp.age = 0.0f;
		sp.max_age = 0.42f;
		sp.base_scale = 0.32f;
		sp.color = color;
		sp.scroll_with_world = false;
		sp.gravity = false;
		impl->sparks.push_back(sp);
	}
}

void SubwayEffekseerVFX::step_vfx(float dt, float scroll_speed, const Vector3 &cam_pos, const Vector3 &cam_dir) {
	if (!initialized || impl->manager == nullptr || dt <= 0.0f) {
		return;
	}
	const float clamped_dt = std::min(dt, 0.05f);

	// 1. Update world-scrolled Effekseer effect handles and prune finished ones
	for (int i = static_cast<int>(impl->active_handles.size()) - 1; i >= 0; --i) {
		auto &e = impl->active_handles[i];
		if (!impl->manager->Exists(e.handle)) {
			impl->active_handles.erase(impl->active_handles.begin() + i);
			continue;
		}
		if (e.scroll_with_world && scroll_speed != 0.0f) {
			e.pos.z += scroll_speed * clamped_dt;
			impl->manager->SetLocation(e.handle, e.pos.x, e.pos.y, e.pos.z);
			if (e.pos.z > 24.0f) {
				impl->manager->StopEffect(e.handle);
				impl->active_handles.erase(impl->active_handles.begin() + i);
			}
		}
	}

	// 2. Step the native Effekseer C++ particle runtime (60 fps frame units)
	impl->manager->Update(clamped_dt * 60.0f);

	// 3. Collect live Effekseer simulated particles via custom Sprite/Ring/Ribbon renderers
	impl->frame_particles.clear();
	Effekseer::Manager::DrawParameter draw_param;
	draw_param.CameraPosition = Effekseer::Vector3D(cam_pos.x, cam_pos.y, cam_pos.z);
	draw_param.CameraFrontDirection = Effekseer::Vector3D(cam_dir.x, cam_dir.y, cam_dir.z);
	draw_param.IsSortingEffectsEnabled = false;
	impl->manager->Draw(draw_param);
	impl->effekseer_rendered_count = static_cast<int>(impl->frame_particles.size());

	// 4. Step burst/shockwave emitter pool and append to unified MultiMesh batch
	for (int i = static_cast<int>(impl->sparks.size()) - 1; i >= 0; --i) {
		auto &sp = impl->sparks[i];
		sp.age += clamped_dt;
		if (sp.age >= sp.max_age) {
			impl->sparks.erase(impl->sparks.begin() + i);
			continue;
		}
		if (sp.gravity) {
			sp.vel.y -= 18.0f * clamped_dt;
		}
		sp.pos += sp.vel * clamped_dt;
		if (sp.scroll_with_world) {
			sp.pos.z += scroll_speed * clamped_dt;
		}
		if (sp.pos.y < 0.06f) {
			sp.pos.y = 0.06f;
			sp.vel.y = std::fabs(sp.vel.y) * 0.35f;
		}

		float life_ratio = 1.0f - (sp.age / sp.max_age);
		subway::RenderedParticle rp;
		rp.pos = sp.pos;
		rp.scale = std::max(0.04f, sp.base_scale * life_ratio);
		rp.color = Color(sp.color.r, sp.color.g, sp.color.b, sp.color.a * life_ratio);
		impl->frame_particles.push_back(rp);
	}
}

void SubwayEffekseerVFX::clear_all() {
	if (initialized && impl->manager != nullptr) {
		impl->manager->StopAllEffects();
	}
	impl->active_handles.clear();
	impl->sparks.clear();
	impl->frame_particles.clear();
	impl->effekseer_rendered_count = 0;
}

PackedFloat32Array SubwayEffekseerVFX::get_multimesh_buffer() const {
	PackedFloat32Array out;
	if (!initialized || impl->frame_particles.empty()) {
		return out;
	}
	const size_t n = impl->frame_particles.size();
	out.resize(static_cast<int64_t>(n * 16));
	float *w = out.ptrw();

	for (size_t i = 0; i < n; ++i) {
		const auto &p = impl->frame_particles[i];
		float s = p.scale;
		float *dst = w + i * 16;
		// Uniform scale + translation 3x4 matrix
		dst[0] = s;
		dst[1] = 0.0f;
		dst[2] = 0.0f;
		dst[3] = p.pos.x;

		dst[4] = 0.0f;
		dst[5] = s;
		dst[6] = 0.0f;
		dst[7] = p.pos.y;

		dst[8] = 0.0f;
		dst[9] = 0.0f;
		dst[10] = s;
		dst[11] = p.pos.z;

		dst[12] = p.color.r;
		dst[13] = p.color.g;
		dst[14] = p.color.b;
		dst[15] = p.color.a;
	}
	return out;
}

int SubwayEffekseerVFX::get_rendered_particle_count() const {
	return static_cast<int>(impl->frame_particles.size());
}

int SubwayEffekseerVFX::get_effekseer_instance_count() const {
	if (!initialized || impl->manager == nullptr) {
		return 0;
	}
	return static_cast<int>(impl->manager->GetTotalInstanceCount());
}

int SubwayEffekseerVFX::get_effekseer_rendered_count() const {
	return impl->effekseer_rendered_count;
}

int SubwayEffekseerVFX::get_loaded_effect_count() const {
	return static_cast<int>(impl->effects.size());
}

void SubwayEffekseerVFX::_bind_methods() {
	ClassDB::bind_method(D_METHOD("init_manager", "max_sprites"), &SubwayEffekseerVFX::init_manager, DEFVAL(2048));
	ClassDB::bind_method(D_METHOD("load_effect_bytes", "name", "bytes"), &SubwayEffekseerVFX::load_effect_bytes);
	ClassDB::bind_method(D_METHOD("play_effect", "name", "pos", "scale", "tint", "scroll_with_world"), &SubwayEffekseerVFX::play_effect);
	ClassDB::bind_method(D_METHOD("set_effect_position", "handle", "pos"), &SubwayEffekseerVFX::set_effect_position);
	ClassDB::bind_method(D_METHOD("stop_effect", "handle"), &SubwayEffekseerVFX::stop_effect);
	ClassDB::bind_method(D_METHOD("spawn_burst", "pos", "color", "count", "speed", "scroll_with_world"), &SubwayEffekseerVFX::spawn_burst);
	ClassDB::bind_method(D_METHOD("spawn_shockwave", "pos", "color", "radius"), &SubwayEffekseerVFX::spawn_shockwave);
	ClassDB::bind_method(D_METHOD("step_vfx", "dt", "scroll_speed", "cam_pos", "cam_dir"), &SubwayEffekseerVFX::step_vfx);
	ClassDB::bind_method(D_METHOD("clear_all"), &SubwayEffekseerVFX::clear_all);
	ClassDB::bind_method(D_METHOD("get_multimesh_buffer"), &SubwayEffekseerVFX::get_multimesh_buffer);
	ClassDB::bind_method(D_METHOD("get_rendered_particle_count"), &SubwayEffekseerVFX::get_rendered_particle_count);
	ClassDB::bind_method(D_METHOD("get_effekseer_instance_count"), &SubwayEffekseerVFX::get_effekseer_instance_count);
	ClassDB::bind_method(D_METHOD("get_effekseer_rendered_count"), &SubwayEffekseerVFX::get_effekseer_rendered_count);
	ClassDB::bind_method(D_METHOD("get_loaded_effect_count"), &SubwayEffekseerVFX::get_loaded_effect_count);
}
