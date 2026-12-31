#include <Jolt/Jolt.h>
#include <Jolt/Core/JobSystemThreadPool.h>
#include <Jolt/Core/TempAllocator.h>
#include <Jolt/Physics/Body/BodyCreationSettings.h>
#include <Jolt/Physics/Body/BodyInterface.h>
#include <Jolt/Physics/Collision/Shape/BoxShape.h>
#include <Jolt/Physics/PhysicsSettings.h>
#include <Jolt/Physics/PhysicsSystem.h>

#include "subway_jolt_sim.h"

#include <godot_cpp/core/class_db.hpp>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <thread>
#include <vector>

using namespace godot;

namespace subway {

namespace Layers {
static constexpr JPH::ObjectLayer NON_MOVING = 0;
static constexpr JPH::ObjectLayer MOVING = 1;
static constexpr JPH::ObjectLayer NUM_LAYERS = 2;
} // namespace Layers

namespace BroadPhaseLayers {
static constexpr JPH::BroadPhaseLayer NON_MOVING(0);
static constexpr JPH::BroadPhaseLayer MOVING(1);
static constexpr JPH::uint NUM_LAYERS = 2;
} // namespace BroadPhaseLayers

class SubwayObjectLayerPairFilter final : public JPH::ObjectLayerPairFilter {
public:
	bool ShouldCollide(JPH::ObjectLayer inObject1, JPH::ObjectLayer inObject2) const override {
		switch (inObject1) {
			case Layers::NON_MOVING:
				return inObject2 == Layers::MOVING;
			case Layers::MOVING:
				return true;
			default:
				return false;
		}
	}
};

class SubwayBPLayerInterface final : public JPH::BroadPhaseLayerInterface {
private:
	JPH::BroadPhaseLayer mObjectToBroadPhase[Layers::NUM_LAYERS];

public:
	SubwayBPLayerInterface() {
		mObjectToBroadPhase[Layers::NON_MOVING] = BroadPhaseLayers::NON_MOVING;
		mObjectToBroadPhase[Layers::MOVING] = BroadPhaseLayers::MOVING;
	}

	JPH::uint GetNumBroadPhaseLayers() const override {
		return BroadPhaseLayers::NUM_LAYERS;
	}

	JPH::BroadPhaseLayer GetBroadPhaseLayer(JPH::ObjectLayer inLayer) const override {
		return mObjectToBroadPhase[inLayer];
	}

#if defined(JPH_EXTERNAL_PROFILE) || defined(JPH_PROFILE_ENABLED)
	const char *GetBroadPhaseLayerName(JPH::BroadPhaseLayer inLayer) const override {
		switch (static_cast<JPH::BroadPhaseLayer::Type>(inLayer)) {
			case 0:
				return "NON_MOVING";
			case 1:
				return "MOVING";
			default:
				return "INVALID";
		}
	}
#endif
};

class SubwayObjectVsBroadPhaseLayerFilter final : public JPH::ObjectVsBroadPhaseLayerFilter {
public:
	bool ShouldCollide(JPH::ObjectLayer inLayer1, JPH::BroadPhaseLayer inLayer2) const override {
		switch (inLayer1) {
			case Layers::NON_MOVING:
				return inLayer2 == BroadPhaseLayers::MOVING;
			case Layers::MOVING:
				return true;
			default:
				return false;
		}
	}
};

struct DebrisEntry {
	JPH::BodyID body_id;
	float half_size = 0.25f;
	float age = 0.0f;
	float max_age = 2.6f;
	Color color = Color(1.0f, 0.7f, 0.2f, 1.0f);
};

struct JoltSimImpl {
	static constexpr size_t MAX_DEBRIS = 160;
	static constexpr size_t MAX_PROXY_OBSTACLES = 24;

	std::unique_ptr<JPH::TempAllocatorImpl> temp_allocator;
	std::unique_ptr<JPH::JobSystemThreadPool> job_system;
	SubwayBPLayerInterface bp_layer_interface;
	SubwayObjectVsBroadPhaseLayerFilter obj_vs_bp_filter;
	SubwayObjectLayerPairFilter obj_vs_obj_filter;
	std::unique_ptr<JPH::PhysicsSystem> physics_system;

	JPH::BodyID floor_body_id;
	std::vector<DebrisEntry> debris;
	std::vector<JPH::BodyID> obstacle_proxies;
	JPH::ShapeRefC unit_box_shape;

	~JoltSimImpl() {
		if (physics_system) {
			JPH::BodyInterface &bi = physics_system->GetBodyInterface();
			for (const auto &d : debris) {
				if (!d.body_id.IsInvalid()) {
					bi.RemoveBody(d.body_id);
					bi.DestroyBody(d.body_id);
				}
			}
			for (const auto &id : obstacle_proxies) {
				if (!id.IsInvalid()) {
					bi.RemoveBody(id);
					bi.DestroyBody(id);
				}
			}
			if (!floor_body_id.IsInvalid()) {
				bi.RemoveBody(floor_body_id);
				bi.DestroyBody(floor_body_id);
			}
		}
		debris.clear();
		obstacle_proxies.clear();
	}
};

} // namespace subway

SubwayJoltSim::SubwayJoltSim() :
		impl(std::make_unique<subway::JoltSimImpl>()) {
}

SubwayJoltSim::~SubwayJoltSim() = default;

float SubwayJoltSim::next_rand_unit() {
	rng_state = rng_state * 1664525u + 1013904223u;
	return static_cast<float>((rng_state >> 8) & 0x00FFFFFFu) / static_cast<float>(0x01000000u);
}

float SubwayJoltSim::next_rand_range(float min_val, float max_val) {
	return min_val + (max_val - min_val) * next_rand_unit();
}

bool SubwayJoltSim::init_world() {
	if (initialized) {
		return true;
	}

	impl->temp_allocator = std::make_unique<JPH::TempAllocatorImpl>(4 * 1024 * 1024);
	unsigned int hw_threads = std::thread::hardware_concurrency();
	int worker_threads = std::max(1, std::min(3, static_cast<int>(hw_threads > 1 ? hw_threads - 1 : 1)));
	impl->job_system = std::make_unique<JPH::JobSystemThreadPool>(JPH::cMaxPhysicsJobs, JPH::cMaxPhysicsBarriers, worker_threads);

	impl->physics_system = std::make_unique<JPH::PhysicsSystem>();
	const JPH::uint max_bodies = 512;
	const JPH::uint num_body_mutexes = 0;
	const JPH::uint max_body_pairs = 1024;
	const JPH::uint max_contact_constraints = 1024;

	impl->physics_system->Init(
			max_bodies,
			num_body_mutexes,
			max_body_pairs,
			max_contact_constraints,
			impl->bp_layer_interface,
			impl->obj_vs_bp_filter,
			impl->obj_vs_obj_filter);

	impl->physics_system->SetGravity(JPH::Vec3(0.0f, -32.0f, 0.0f));

	JPH::BodyInterface &bi = impl->physics_system->GetBodyInterface();

	// Static corridor floor at y = 0 (top surface)
	JPH::BoxShapeSettings floor_shape_settings(JPH::Vec3(30.0f, 1.0f, 140.0f));
	JPH::ShapeSettings::ShapeResult floor_shape_result = floor_shape_settings.Create();
	if (floor_shape_result.HasError()) {
		return false;
	}
	JPH::BodyCreationSettings floor_settings(
			floor_shape_result.Get(),
			JPH::RVec3(0.0, -1.0, -40.0),
			JPH::Quat::sIdentity(),
			JPH::EMotionType::Static,
			subway::Layers::NON_MOVING);
	floor_settings.mFriction = 0.65f;
	floor_settings.mRestitution = 0.42f;
	impl->floor_body_id = bi.CreateAndAddBody(floor_settings, JPH::EActivation::DontActivate);

	impl->physics_system->OptimizeBroadPhase();
	initialized = true;
	return true;
}

void SubwayJoltSim::spawn_voxel_debris(const Vector3 &origin, int count, const Color &base_color, const Vector3 &impact_velocity) {
	if (!initialized && !init_world()) {
		return;
	}
	count = std::clamp(count, 1, 48);
	JPH::BodyInterface &bi = impl->physics_system->GetBodyInterface();

	for (int i = 0; i < count; ++i) {
		if (impl->debris.size() >= subway::JoltSimImpl::MAX_DEBRIS) {
			const auto &oldest = impl->debris.front();
			if (!oldest.body_id.IsInvalid()) {
				bi.RemoveBody(oldest.body_id);
				bi.DestroyBody(oldest.body_id);
			}
			impl->debris.erase(impl->debris.begin());
		}

		float half_s = next_rand_range(0.14f, 0.30f);
		JPH::BoxShapeSettings box_settings(JPH::Vec3(half_s, half_s, half_s));
		box_settings.mConvexRadius = std::min(0.04f, half_s * 0.25f);
		auto shape_res = box_settings.Create();
		if (shape_res.HasError()) {
			continue;
		}

		float ox = origin.x + next_rand_range(-1.15f, 1.15f);
		float oy = std::max(half_s + 0.08f, origin.y + next_rand_range(-0.45f, 1.25f));
		float oz = origin.z + next_rand_range(-0.45f, 0.45f);

		JPH::BodyCreationSettings body_settings(
				shape_res.Get(),
				JPH::RVec3(ox, oy, oz),
				JPH::Quat::sRotation(JPH::Vec3(0.0f, 1.0f, 0.0f), next_rand_range(0.0f, 6.283f)),
				JPH::EMotionType::Dynamic,
				subway::Layers::MOVING);
		body_settings.mRestitution = 0.48f;
		body_settings.mFriction = 0.55f;
		body_settings.mLinearDamping = 0.08f;
		body_settings.mAngularDamping = 0.05f;

		JPH::BodyID id = bi.CreateAndAddBody(body_settings, JPH::EActivation::Activate);
		if (id.IsInvalid()) {
			continue;
		}

		float vx = impact_velocity.x + (ox - origin.x) * next_rand_range(4.5f, 8.5f) + next_rand_range(-3.0f, 3.0f);
		float vy = impact_velocity.y + next_rand_range(5.5f, 14.5f);
		float vz = impact_velocity.z + next_rand_range(-14.0f, -3.5f);
		bi.SetLinearVelocity(id, JPH::Vec3(vx, vy, vz));
		bi.SetAngularVelocity(id, JPH::Vec3(next_rand_range(-14.0f, 14.0f), next_rand_range(-14.0f, 14.0f), next_rand_range(-14.0f, 14.0f)));

		float shade = next_rand_range(0.78f, 1.22f);
		Color c(
				std::clamp(base_color.r * shade, 0.0f, 1.0f),
				std::clamp(base_color.g * shade, 0.0f, 1.0f),
				std::clamp(base_color.b * shade, 0.0f, 1.0f),
				1.0f);

		subway::DebrisEntry entry;
		entry.body_id = id;
		entry.half_size = half_s;
		entry.age = 0.0f;
		entry.max_age = next_rand_range(1.9f, 2.9f);
		entry.color = c;
		impl->debris.push_back(entry);
	}
}

void SubwayJoltSim::spawn_impact_burst(const Vector3 &origin, int count, const Color &base_color) {
	spawn_voxel_debris(origin, count, base_color, Vector3(0.0f, 2.0f, 2.0f));
}

void SubwayJoltSim::sync_obstacle_boxes(const PackedFloat32Array &boxes) {
	if (!initialized && !init_world()) {
		return;
	}
	JPH::BodyInterface &bi = impl->physics_system->GetBodyInterface();

	// Clear previous proxy bodies cleanly
	for (const auto &id : impl->obstacle_proxies) {
		if (!id.IsInvalid()) {
			bi.RemoveBody(id);
			bi.DestroyBody(id);
		}
	}
	impl->obstacle_proxies.clear();

	const int count = std::min(static_cast<int>(boxes.size() / 6), static_cast<int>(subway::JoltSimImpl::MAX_PROXY_OBSTACLES));
	const float *ptr = boxes.ptr();
	for (int i = 0; i < count; ++i) {
		float cx = ptr[i * 6 + 0];
		float cy = ptr[i * 6 + 1];
		float cz = ptr[i * 6 + 2];
		float hx = std::max(0.15f, ptr[i * 6 + 3]);
		float hy = std::max(0.15f, ptr[i * 6 + 4]);
		float hz = std::max(0.15f, ptr[i * 6 + 5]);

		if (cz < -45.0f || cz > 20.0f) {
			continue;
		}

		JPH::BoxShapeSettings shape_settings(JPH::Vec3(hx, hy, hz));
		auto res = shape_settings.Create();
		if (res.HasError()) {
			continue;
		}

		JPH::BodyCreationSettings bcs(
				res.Get(),
				JPH::RVec3(cx, cy, cz),
				JPH::Quat::sIdentity(),
				JPH::EMotionType::Static,
				subway::Layers::NON_MOVING);
		bcs.mRestitution = 0.35f;
		bcs.mFriction = 0.5f;

		JPH::BodyID id = bi.CreateAndAddBody(bcs, JPH::EActivation::DontActivate);
		if (!id.IsInvalid()) {
			impl->obstacle_proxies.push_back(id);
		}
	}
}

void SubwayJoltSim::step_world(float dt, float scroll_speed) {
	if (!initialized || dt <= 0.0f) {
		return;
	}
	auto t0 = std::chrono::steady_clock::now();

	const float clamped_dt = std::min(dt, 0.05f);
	JPH::BodyInterface &bi = impl->physics_system->GetBodyInterface();

	// Scroll active debris along +Z so shards stay grounded to the moving subway world
	if (scroll_speed != 0.0f) {
		const double dz = static_cast<double>(scroll_speed * clamped_dt);
		for (auto &d : impl->debris) {
			if (d.body_id.IsInvalid()) {
				continue;
			}
			JPH::RVec3 p = bi.GetPosition(d.body_id);
			bi.SetPosition(d.body_id, JPH::RVec3(p.GetX(), p.GetY(), p.GetZ() + dz), JPH::EActivation::DontActivate);
		}
	}

	const int collision_steps = 1;
	impl->physics_system->Update(clamped_dt, collision_steps, impl->temp_allocator.get(), impl->job_system.get());

	// Age & cull expired or far-behind debris
	for (int i = static_cast<int>(impl->debris.size()) - 1; i >= 0; --i) {
		auto &d = impl->debris[i];
		d.age += clamped_dt;
		JPH::RVec3 p = bi.GetPosition(d.body_id);
		if (d.age >= d.max_age || p.GetZ() > 24.0 || p.GetY() < -6.0) {
			bi.RemoveBody(d.body_id);
			bi.DestroyBody(d.body_id);
			impl->debris.erase(impl->debris.begin() + i);
		}
	}

	auto t1 = std::chrono::steady_clock::now();
	last_step_ms = std::chrono::duration<float, std::milli>(t1 - t0).count();
}

void SubwayJoltSim::clear_debris() {
	if (!initialized) {
		return;
	}
	JPH::BodyInterface &bi = impl->physics_system->GetBodyInterface();
	for (const auto &d : impl->debris) {
		if (!d.body_id.IsInvalid()) {
			bi.RemoveBody(d.body_id);
			bi.DestroyBody(d.body_id);
		}
	}
	impl->debris.clear();
}

PackedFloat32Array SubwayJoltSim::get_debris_multimesh_buffer() const {
	PackedFloat32Array out;
	if (!initialized || impl->debris.empty()) {
		return out;
	}

	const size_t n = impl->debris.size();
	out.resize(static_cast<int64_t>(n * 16));
	float *w = out.ptrw();

	const JPH::BodyInterface &bi = impl->physics_system->GetBodyInterface();
	for (size_t i = 0; i < n; ++i) {
		const auto &d = impl->debris[i];
		JPH::RMat44 m = bi.GetWorldTransform(d.body_id);

		// Shrink smoothly over the final 0.45s of life
		float life_left = std::max(0.0f, d.max_age - d.age);
		float shrink = life_left < 0.45f ? std::max(0.01f, life_left / 0.45f) : 1.0f;
		float full_scale = d.half_size * 2.0f * shrink;

		JPH::Vec3 ax = m.GetAxisX() * full_scale;
		JPH::Vec3 ay = m.GetAxisY() * full_scale;
		JPH::Vec3 az = m.GetAxisZ() * full_scale;
		JPH::RVec3 tr = m.GetTranslation();

		float *dst = w + i * 16;
		// Row 0
		dst[0] = ax.GetX();
		dst[1] = ay.GetX();
		dst[2] = az.GetX();
		dst[3] = static_cast<float>(tr.GetX());
		// Row 1
		dst[4] = ax.GetY();
		dst[5] = ay.GetY();
		dst[6] = az.GetY();
		dst[7] = static_cast<float>(tr.GetY());
		// Row 2
		dst[8] = ax.GetZ();
		dst[9] = ay.GetZ();
		dst[10] = az.GetZ();
		dst[11] = static_cast<float>(tr.GetZ());
		// Color RGBA
		dst[12] = d.color.r;
		dst[13] = d.color.g;
		dst[14] = d.color.b;
		dst[15] = d.color.a;
	}
	return out;
}

int SubwayJoltSim::get_active_debris_count() const {
	return static_cast<int>(impl->debris.size());
}

int SubwayJoltSim::get_total_body_count() const {
	if (!initialized || !impl->physics_system) {
		return 0;
	}
	return static_cast<int>(impl->physics_system->GetNumBodies());
}

float SubwayJoltSim::get_last_step_ms() const {
	return last_step_ms;
}

String SubwayJoltSim::get_jolt_version() const {
	return String("JoltPhysics 5.7.0 (Native C++ GDExtension)");
}

void SubwayJoltSim::_bind_methods() {
	ClassDB::bind_method(D_METHOD("init_world"), &SubwayJoltSim::init_world);
	ClassDB::bind_method(D_METHOD("step_world", "dt", "scroll_speed"), &SubwayJoltSim::step_world);
	ClassDB::bind_method(D_METHOD("spawn_voxel_debris", "origin", "count", "base_color", "impact_velocity"), &SubwayJoltSim::spawn_voxel_debris);
	ClassDB::bind_method(D_METHOD("spawn_impact_burst", "origin", "count", "base_color"), &SubwayJoltSim::spawn_impact_burst);
	ClassDB::bind_method(D_METHOD("sync_obstacle_boxes", "boxes"), &SubwayJoltSim::sync_obstacle_boxes);
	ClassDB::bind_method(D_METHOD("clear_debris"), &SubwayJoltSim::clear_debris);
	ClassDB::bind_method(D_METHOD("get_debris_multimesh_buffer"), &SubwayJoltSim::get_debris_multimesh_buffer);
	ClassDB::bind_method(D_METHOD("get_active_debris_count"), &SubwayJoltSim::get_active_debris_count);
	ClassDB::bind_method(D_METHOD("get_total_body_count"), &SubwayJoltSim::get_total_body_count);
	ClassDB::bind_method(D_METHOD("get_last_step_ms"), &SubwayJoltSim::get_last_step_ms);
	ClassDB::bind_method(D_METHOD("get_jolt_version"), &SubwayJoltSim::get_jolt_version);
}
