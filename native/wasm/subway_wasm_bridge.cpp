// Native C++ WebAssembly bridge compiling JoltPhysics + Effekseer + Recast/DetourCrowd into subway_core.wasm
#include <Jolt/Jolt.h>
#include <Jolt/Core/Factory.h>
#include <Jolt/Core/JobSystemSingleThreaded.h>
#include <Jolt/Core/TempAllocator.h>
#include <Jolt/Physics/Body/BodyCreationSettings.h>
#include <Jolt/Physics/Body/BodyInterface.h>
#include <Jolt/Physics/Collision/Shape/BoxShape.h>
#include <Jolt/Physics/PhysicsSettings.h>
#include <Jolt/Physics/PhysicsSystem.h>
#include <Jolt/RegisterTypes.h>

#include <Effekseer.h>
#include <Effekseer/Effekseer.MaterialLoader.h>
#include <Effekseer/Effekseer.TextureLoader.h>
#include <Effekseer/Renderer/Effekseer.RibbonRenderer.h>
#include <Effekseer/Renderer/Effekseer.RingRenderer.h>
#include <Effekseer/Renderer/Effekseer.SpriteRenderer.h>

#include <DetourCommon.h>
#include <DetourCrowd.h>
#include <DetourNavMesh.h>
#include <DetourNavMeshBuilder.h>
#include <DetourNavMeshQuery.h>
#include <Recast.h>

#include <emscripten/emscripten.h>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <memory>
#include <string>
#include <unordered_map>
#include <vector>

namespace {

// ============================================================
// RNG helper
// ============================================================
uint32_t g_rng = 0x5EEDBEEFu;
inline float rand_unit() {
	g_rng = g_rng * 1664525u + 1013904223u;
	return static_cast<float>((g_rng >> 8) & 0x00FFFFFFu) / static_cast<float>(0x01000000u);
}
inline float rand_range(float a, float b) {
	return a + (b - a) * rand_unit();
}

// ============================================================
// 1. JOLT PHYSICS (Single-threaded WASM for 100% Safari/Chrome compatibility)
// ============================================================
namespace Layers {
static constexpr JPH::ObjectLayer NON_MOVING = 0;
static constexpr JPH::ObjectLayer MOVING = 1;
static constexpr JPH::ObjectLayer NUM_LAYERS = 2;
} // namespace Layers

namespace BPLayers {
static constexpr JPH::BroadPhaseLayer NON_MOVING(0);
static constexpr JPH::BroadPhaseLayer MOVING(1);
static constexpr JPH::uint NUM_LAYERS = 2;
} // namespace BPLayers

class WasmObjPairFilter final : public JPH::ObjectLayerPairFilter {
public:
	bool ShouldCollide(JPH::ObjectLayer a, JPH::ObjectLayer b) const override {
		return a == Layers::MOVING || b == Layers::MOVING;
	}
};

class WasmBPLayerInterface final : public JPH::BroadPhaseLayerInterface {
	JPH::BroadPhaseLayer map_[Layers::NUM_LAYERS] = {BPLayers::NON_MOVING, BPLayers::MOVING};
public:
	JPH::uint GetNumBroadPhaseLayers() const override { return BPLayers::NUM_LAYERS; }
	JPH::BroadPhaseLayer GetBroadPhaseLayer(JPH::ObjectLayer l) const override { return map_[l]; }
#if defined(JPH_EXTERNAL_PROFILE) || defined(JPH_PROFILE_ENABLED)
	const char *GetBroadPhaseLayerName(JPH::BroadPhaseLayer l) const override {
		return l == BPLayers::NON_MOVING ? "NON_MOVING" : "MOVING";
	}
#endif
};

class WasmObjVsBPFilter final : public JPH::ObjectVsBroadPhaseLayerFilter {
public:
	bool ShouldCollide(JPH::ObjectLayer a, JPH::BroadPhaseLayer b) const override {
		return a == Layers::MOVING || b == BPLayers::MOVING;
	}
};

struct DebrisPiece {
	JPH::BodyID id;
	float half_size = 0.24f;
	float age = 0.0f;
	float max_age = 2.4f;
	float r = 1.0f, g = 0.6f, b = 0.2f;
};

struct JoltState {
	static constexpr size_t MAX_DEBRIS = 140;
	static constexpr size_t MAX_PROXIES = 20;

	bool ready = false;
	std::unique_ptr<JPH::TempAllocatorImpl> temp_alloc;
	std::unique_ptr<JPH::JobSystemSingleThreaded> job_sys;
	WasmBPLayerInterface bp_iface;
	WasmObjVsBPFilter obj_bp_filter;
	WasmObjPairFilter obj_pair_filter;
	std::unique_ptr<JPH::PhysicsSystem> phys;
	JPH::BodyID floor_id;
	std::vector<DebrisPiece> debris;
	std::vector<JPH::BodyID> proxies;
	// Output buffer: 19 floats per debris [16-float column-major mat4, r, g, b]
	std::vector<float> out_buf;
	float last_step_ms = 0.0f;
} g_jolt;

// ============================================================
// 2. EFFEKSEER (Real Effekseer::Manager + custom Sprite/Ring/Ribbon collectors)
// ============================================================
struct RenderedParticle {
	float x, y, z, scale, r, g, b, a;
};

struct SparkParticle {
	float x, y, z, vx, vy, vz, age, max_age, base_scale, r, g, b;
	bool scroll_world;
	bool gravity;
};

struct ActiveEfk {
	Effekseer::Handle handle;
	float x, y, z;
	bool scroll_world;
};

class NoopTexLoader final : public Effekseer::TextureLoader {
public:
	Effekseer::TextureRef Load(const char16_t *, Effekseer::TextureType) override { return nullptr; }
	Effekseer::TextureRef Load(const void *, int32_t, Effekseer::TextureType, bool) override { return nullptr; }
	void Unload(Effekseer::TextureRef) override {}
};

class NoopMatLoader final : public Effekseer::MaterialLoader {
public:
	Effekseer::MaterialRef Load(const char16_t *) override { return nullptr; }
	Effekseer::MaterialRef Load(const void *, int32_t, Effekseer::MaterialFileType) override { return nullptr; }
	void Unload(Effekseer::MaterialRef) override {}
};

class WasmSpriteCollector final : public Effekseer::SpriteRenderer {
public:
	std::vector<RenderedParticle> *sink = nullptr;
	void Rendering(const NodeParameter &p, const InstanceParameter &ip, void *) override {
		if (!sink || sink->size() >= 1400) return;
		Effekseer::SIMD::Vec3f t = ip.SRTMatrix43.GetTranslation();
		Effekseer::SIMD::Vec3f s = ip.SRTMatrix43.GetScale();
		float dx = std::fabs(ip.Positions[1].GetX() - ip.Positions[0].GetX());
		float dy = std::fabs(ip.Positions[2].GetY() - ip.Positions[0].GetY());
		float avg_s = std::max(0.08f, (std::fabs(s.GetX()) + std::fabs(s.GetY()) + std::fabs(s.GetZ())) / 3.0f);
		float sz = std::clamp(std::max(0.12f, std::max(dx, dy)) * avg_s * p.Maginification * 0.45f, 0.08f, 1.35f);
		float a = static_cast<float>(ip.AllColor.A) / 255.0f;
		if (a <= 0.02f) return;
		sink->push_back({t.GetX(), t.GetY(), t.GetZ(), sz,
				ip.AllColor.R / 255.0f, ip.AllColor.G / 255.0f, ip.AllColor.B / 255.0f, a});
	}
};

class WasmRingCollector final : public Effekseer::RingRenderer {
public:
	std::vector<RenderedParticle> *sink = nullptr;
	void Rendering(const NodeParameter &p, const InstanceParameter &ip, void *) override {
		if (!sink || sink->size() >= 1400) return;
		Effekseer::SIMD::Vec3f c = ip.SRTMatrix43.GetTranslation();
		Effekseer::SIMD::Vec3f s = ip.SRTMatrix43.GetScale();
		float rad = std::clamp(ip.OuterLocation.GetX() * std::max(0.2f, std::fabs(s.GetX())) * p.Maginification, 0.25f, 2.8f);
		float a = ip.CenterColor.A / 255.0f;
		if (a <= 0.02f) return;
		for (int i = 0; i < 10 && sink->size() < 1400; ++i) {
			float ang = 6.2831853f * i / 10.0f;
			sink->push_back({c.GetX() + std::cos(ang) * rad, c.GetY() + 0.1f, c.GetZ() + std::sin(ang) * rad,
					std::clamp(rad * 0.26f, 0.12f, 0.55f),
					ip.CenterColor.R / 255.0f, ip.CenterColor.G / 255.0f, ip.CenterColor.B / 255.0f, a});
		}
	}
};

class WasmRibbonCollector final : public Effekseer::RibbonRenderer {
public:
	std::vector<RenderedParticle> *sink = nullptr;
	void Rendering(const NodeParameter &p, const InstanceParameter &ip, void *) override {
		if (!sink || sink->size() >= 1400) return;
		Effekseer::SIMD::Vec3f t = ip.SRTMatrix43.GetTranslation();
		float a = ip.AllColor.A / 255.0f;
		if (a <= 0.02f) return;
		sink->push_back({t.GetX(), t.GetY(), t.GetZ(), std::clamp(p.Maginification * 0.28f, 0.1f, 0.65f),
				ip.AllColor.R / 255.0f, ip.AllColor.G / 255.0f, ip.AllColor.B / 255.0f, a});
	}
};

struct EfkState {
	bool ready = false;
	Effekseer::ManagerRef manager;
	std::unordered_map<std::string, Effekseer::EffectRef> effects;
	std::vector<ActiveEfk> active_handles;
	std::vector<SparkParticle> sparks;
	std::vector<RenderedParticle> frame_particles;
	int efk_rendered_count = 0;
} g_efk;

// ============================================================
// 3. RECAST NAVIGATION + DETOUR CROWD
// ============================================================
struct AgentGoal {
	float pos[3] = {0, 0, 4.2f};
	float target[3] = {0, 0, 4.2f};
	float vel[3] = {0, 0, 0};
	float radius = 0.42f;
	float max_speed = 16.0f;
	float max_accel = 44.0f;
	int crowd_id = -1;
};

struct RecastState {
	static constexpr int MAX_AGENTS = 5;
	static constexpr float BMIN_X = -6.2f, BMAX_X = 6.2f;
	static constexpr float BMIN_Y = -0.5f, BMAX_Y = 4.5f;
	static constexpr float BMIN_Z = -44.0f, BMAX_Z = 20.0f;

	rcContext ctx;
	dtNavMesh *nav_mesh = nullptr;
	dtNavMeshQuery *nav_query = nullptr;
	dtCrowd *crowd = nullptr;
	AgentGoal agents[MAX_AGENTS];
	std::vector<float> debug_edges; // 6 floats per edge (ax,ay,az,bx,by,bz)
	std::vector<float> path_edges;  // 6 floats per segment across all agents
	int poly_count = 0;
	float last_build_ms = 0.0f;

	void init_defaults() {
		agents[0] = {{-1.45f, 0, 4.2f}, {-1.45f, 0, 4.2f}, {0, 0, 0}, 0.45f, 16.0f, 48.0f, -1};
		agents[1] = {{1.45f, 0, 4.5f}, {1.45f, 0, 4.5f}, {0, 0, 0}, 0.36f, 18.0f, 54.0f, -1};
		for (int i = 2; i < MAX_AGENTS; ++i) {
			float lx = (i - 3) * 3.2f;
			float lz = -10.0f - (i - 2) * 10.0f;
			agents[i] = {{lx, 0, lz}, {lx, 0, lz}, {0, 0, 0}, 0.38f, 14.5f, 38.0f, -1};
		}
	}

	void cleanup() {
		if (crowd) { dtFreeCrowd(crowd); crowd = nullptr; }
		if (nav_query) { dtFreeNavMeshQuery(nav_query); nav_query = nullptr; }
		if (nav_mesh) { dtFreeNavMesh(nav_mesh); nav_mesh = nullptr; }
		for (int i = 0; i < MAX_AGENTS; ++i) agents[i].crowd_id = -1;
	}
} g_recast;

void append_quad(std::vector<float> &v, std::vector<int> &t,
		float x0, float y0, float z0, float x1, float y1, float z1,
		float x2, float y2, float z2, float x3, float y3, float z3) {
	int b = static_cast<int>(v.size() / 3);
	v.insert(v.end(), {x0, y0, z0, x1, y1, z1, x2, y2, z2, x3, y3, z3});
	t.insert(t.end(), {b, b + 1, b + 2, b, b + 2, b + 3});
}

void append_box(std::vector<float> &v, std::vector<int> &t,
		float cx, float cy, float cz, float hx, float hy, float hz) {
	float x0 = cx - hx, x1 = cx + hx, y0 = cy - hy, y1 = cy + hy, z0 = cz - hz, z1 = cz + hz;
	append_quad(v, t, x0, y1, z1, x1, y1, z1, x1, y1, z0, x0, y1, z0);
	append_quad(v, t, x0, y0, z1, x1, y0, z1, x1, y1, z1, x0, y1, z1);
	append_quad(v, t, x1, y0, z0, x0, y0, z0, x0, y1, z0, x1, y1, z0);
	append_quad(v, t, x0, y0, z0, x0, y0, z1, x0, y1, z1, x0, y1, z0);
	append_quad(v, t, x1, y0, z1, x1, y0, z0, x1, y1, z0, x1, y1, z1);
}

} // namespace

extern "C" {

// -------- INIT --------
EMSCRIPTEN_KEEPALIVE int sc_init() {
	if (!g_jolt.ready) {
		JPH::RegisterDefaultAllocator();
		JPH::Factory::sInstance = new JPH::Factory();
		JPH::RegisterTypes();

		g_jolt.temp_alloc = std::make_unique<JPH::TempAllocatorImpl>(2 * 1024 * 1024);
		g_jolt.job_sys = std::make_unique<JPH::JobSystemSingleThreaded>(JPH::cMaxPhysicsJobs);
		g_jolt.phys = std::make_unique<JPH::PhysicsSystem>();
		g_jolt.phys->Init(384, 0, 768, 768, g_jolt.bp_iface, g_jolt.obj_bp_filter, g_jolt.obj_pair_filter);
		g_jolt.phys->SetGravity(JPH::Vec3(0.0f, -32.0f, 0.0f));

		JPH::BodyInterface &bi = g_jolt.phys->GetBodyInterface();
		auto floor_shape = JPH::BoxShapeSettings(JPH::Vec3(30.0f, 1.0f, 140.0f)).Create();
		JPH::BodyCreationSettings floor_bcs(floor_shape.Get(), JPH::RVec3(0.0, -1.0, -40.0),
				JPH::Quat::sIdentity(), JPH::EMotionType::Static, Layers::NON_MOVING);
		floor_bcs.mFriction = 0.65f;
		floor_bcs.mRestitution = 0.42f;
		g_jolt.floor_id = bi.CreateAndAddBody(floor_bcs, JPH::EActivation::DontActivate);
		g_jolt.phys->OptimizeBroadPhase();
		g_jolt.ready = true;
	}

	if (!g_efk.ready) {
		g_efk.manager = Effekseer::Manager::Create(1600);
		if (g_efk.manager != nullptr) {
			g_efk.manager->SetCoordinateSystem(Effekseer::CoordinateSystem::RH);
			auto sr = Effekseer::MakeRefPtr<WasmSpriteCollector>();
			sr->sink = &g_efk.frame_particles;
			auto rr = Effekseer::MakeRefPtr<WasmRingCollector>();
			rr->sink = &g_efk.frame_particles;
			auto rbr = Effekseer::MakeRefPtr<WasmRibbonCollector>();
			rbr->sink = &g_efk.frame_particles;
			g_efk.manager->SetSpriteRenderer(sr);
			g_efk.manager->SetRingRenderer(rr);
			g_efk.manager->SetRibbonRenderer(rbr);
			g_efk.manager->SetTextureLoader(Effekseer::MakeRefPtr<NoopTexLoader>());
			g_efk.manager->SetMaterialLoader(Effekseer::MakeRefPtr<NoopMatLoader>());
			g_efk.ready = true;
		}
	}

	g_recast.init_defaults();
	return (g_jolt.ready && g_efk.ready) ? 1 : 0;
}

// -------- JOLT PHYSICS API --------
EMSCRIPTEN_KEEPALIVE void sc_jolt_spawn_debris(float ox, float oy, float oz, int count,
		float cr, float cg, float cb, float ivx, float ivy, float ivz) {
	if (!g_jolt.ready) return;
	count = std::clamp(count, 1, 36);
	JPH::BodyInterface &bi = g_jolt.phys->GetBodyInterface();

	for (int i = 0; i < count; ++i) {
		if (g_jolt.debris.size() >= JoltState::MAX_DEBRIS) {
			bi.RemoveBody(g_jolt.debris.front().id);
			bi.DestroyBody(g_jolt.debris.front().id);
			g_jolt.debris.erase(g_jolt.debris.begin());
		}
		float hs = rand_range(0.14f, 0.29f);
		JPH::BoxShapeSettings bs(JPH::Vec3(hs, hs, hs));
		bs.mConvexRadius = std::min(0.04f, hs * 0.25f);
		auto res = bs.Create();
		if (res.HasError()) continue;

		float px = ox + rand_range(-1.1f, 1.1f);
		float py = std::max(hs + 0.08f, oy + rand_range(-0.4f, 1.2f));
		float pz = oz + rand_range(-0.4f, 0.4f);

		JPH::BodyCreationSettings bcs(res.Get(), JPH::RVec3(px, py, pz),
				JPH::Quat::sRotation(JPH::Vec3(0, 1, 0), rand_range(0, 6.283f)),
				JPH::EMotionType::Dynamic, Layers::MOVING);
		bcs.mRestitution = 0.48f;
		bcs.mFriction = 0.55f;
		bcs.mLinearDamping = 0.08f;
		bcs.mAngularDamping = 0.05f;
		JPH::BodyID id = bi.CreateAndAddBody(bcs, JPH::EActivation::Activate);
		if (id.IsInvalid()) continue;

		bi.SetLinearVelocity(id, JPH::Vec3(
				ivx + (px - ox) * rand_range(4.5f, 8.5f) + rand_range(-3.0f, 3.0f),
				ivy + rand_range(5.5f, 14.0f),
				ivz + rand_range(-12.0f, -2.5f)));
		bi.SetAngularVelocity(id, JPH::Vec3(rand_range(-13, 13), rand_range(-13, 13), rand_range(-13, 13)));

		float sh = rand_range(0.78f, 1.22f);
		g_jolt.debris.push_back({id, hs, 0.0f, rand_range(1.8f, 2.7f),
				std::clamp(cr * sh, 0.0f, 1.0f), std::clamp(cg * sh, 0.0f, 1.0f), std::clamp(cb * sh, 0.0f, 1.0f)});
	}
}

EMSCRIPTEN_KEEPALIVE void sc_jolt_sync_obstacles(const float *boxes, int box_count) {
	if (!g_jolt.ready) return;
	JPH::BodyInterface &bi = g_jolt.phys->GetBodyInterface();
	for (auto id : g_jolt.proxies) {
		bi.RemoveBody(id);
		bi.DestroyBody(id);
	}
	g_jolt.proxies.clear();

	int n = std::min(box_count, static_cast<int>(JoltState::MAX_PROXIES));
	for (int i = 0; i < n; ++i) {
		float cx = boxes[i * 6 + 0], cy = boxes[i * 6 + 1], cz = boxes[i * 6 + 2];
		float hx = std::max(0.15f, boxes[i * 6 + 3]), hy = std::max(0.15f, boxes[i * 6 + 4]), hz = std::max(0.15f, boxes[i * 6 + 5]);
		if (cz < -44.0f || cz > 20.0f) continue;
		auto res = JPH::BoxShapeSettings(JPH::Vec3(hx, hy, hz)).Create();
		if (res.HasError()) continue;
		JPH::BodyCreationSettings bcs(res.Get(), JPH::RVec3(cx, cy, cz), JPH::Quat::sIdentity(),
				JPH::EMotionType::Static, Layers::NON_MOVING);
		JPH::BodyID id = bi.CreateAndAddBody(bcs, JPH::EActivation::DontActivate);
		if (!id.IsInvalid()) g_jolt.proxies.push_back(id);
	}
}

EMSCRIPTEN_KEEPALIVE void sc_jolt_step(float dt, float scroll_speed) {
	if (!g_jolt.ready || dt <= 0.0f) return;
	auto t0 = std::chrono::steady_clock::now();
	float cdt = std::min(dt, 0.05f);
	JPH::BodyInterface &bi = g_jolt.phys->GetBodyInterface();

	if (scroll_speed != 0.0f) {
		double dz = static_cast<double>(scroll_speed * cdt);
		for (auto &d : g_jolt.debris) {
			JPH::RVec3 p = bi.GetPosition(d.id);
			bi.SetPosition(d.id, JPH::RVec3(p.GetX(), p.GetY(), p.GetZ() + dz), JPH::EActivation::DontActivate);
		}
	}

	g_jolt.phys->Update(cdt, 1, g_jolt.temp_alloc.get(), g_jolt.job_sys.get());

	for (int i = static_cast<int>(g_jolt.debris.size()) - 1; i >= 0; --i) {
		auto &d = g_jolt.debris[i];
		d.age += cdt;
		JPH::RVec3 p = bi.GetPosition(d.id);
		if (d.age >= d.max_age || p.GetZ() > 24.0 || p.GetY() < -6.0) {
			bi.RemoveBody(d.id);
			bi.DestroyBody(d.id);
			g_jolt.debris.erase(g_jolt.debris.begin() + i);
		}
	}

	// Pack 19 floats/debris: 16-float column-major mat4 (Three.js Matrix4.elements!) + r, g, b
	g_jolt.out_buf.resize(g_jolt.debris.size() * 19);
	for (size_t i = 0; i < g_jolt.debris.size(); ++i) {
		const auto &d = g_jolt.debris[i];
		JPH::RMat44 m = bi.GetWorldTransform(d.id);
		float left = std::max(0.0f, d.max_age - d.age);
		float sc = d.half_size * 2.0f * (left < 0.45f ? std::max(0.01f, left / 0.45f) : 1.0f);
		JPH::Vec3 ax = m.GetAxisX() * sc, ay = m.GetAxisY() * sc, az = m.GetAxisZ() * sc;
		JPH::RVec3 tr = m.GetTranslation();
		float *dst = &g_jolt.out_buf[i * 19];
		dst[0] = ax.GetX(); dst[1] = ax.GetY(); dst[2] = ax.GetZ(); dst[3] = 0.0f;
		dst[4] = ay.GetX(); dst[5] = ay.GetY(); dst[6] = ay.GetZ(); dst[7] = 0.0f;
		dst[8] = az.GetX(); dst[9] = az.GetY(); dst[10] = az.GetZ(); dst[11] = 0.0f;
		dst[12] = static_cast<float>(tr.GetX()); dst[13] = static_cast<float>(tr.GetY()); dst[14] = static_cast<float>(tr.GetZ()); dst[15] = 1.0f;
		dst[16] = d.r; dst[17] = d.g; dst[18] = d.b;
	}

	auto t1 = std::chrono::steady_clock::now();
	g_jolt.last_step_ms = std::chrono::duration<float, std::milli>(t1 - t0).count();
}

EMSCRIPTEN_KEEPALIVE void sc_jolt_clear() {
	if (!g_jolt.ready) return;
	JPH::BodyInterface &bi = g_jolt.phys->GetBodyInterface();
	for (auto &d : g_jolt.debris) { bi.RemoveBody(d.id); bi.DestroyBody(d.id); }
	g_jolt.debris.clear();
	g_jolt.out_buf.clear();
}

EMSCRIPTEN_KEEPALIVE int sc_jolt_debris_count() { return static_cast<int>(g_jolt.debris.size()); }
EMSCRIPTEN_KEEPALIVE int sc_jolt_total_bodies() { return g_jolt.ready ? static_cast<int>(g_jolt.phys->GetNumBodies()) : 0; }
EMSCRIPTEN_KEEPALIVE float sc_jolt_last_ms() { return g_jolt.last_step_ms; }
EMSCRIPTEN_KEEPALIVE const float *sc_jolt_debris_ptr() { return g_jolt.out_buf.empty() ? nullptr : g_jolt.out_buf.data(); }

// -------- EFFEKSEER VFX API --------
EMSCRIPTEN_KEEPALIVE int sc_efk_load_effect(const char *name, const uint8_t *data, int size) {
	if (!g_efk.ready || !name || !data || size <= 0) return 0;
	auto eff = Effekseer::Effect::Create(g_efk.manager, data, size, 1.0f);
	if (eff == nullptr) return 0;
	g_efk.effects[std::string(name)] = eff;
	return 1;
}

EMSCRIPTEN_KEEPALIVE int sc_efk_play(const char *name, float x, float y, float z, float scale,
		float r, float g, float b, float a, int scroll_world) {
	if (!g_efk.ready || !name) return -1;
	auto it = g_efk.effects.find(std::string(name));
	if (it == g_efk.effects.end() || it->second == nullptr) return -1;
	Effekseer::Handle h = g_efk.manager->Play(it->second, x, y, z);
	if (h < 0) return -1;
	float s = std::clamp(scale, 0.05f, 6.0f);
	g_efk.manager->SetScale(h, s, s, s);
	g_efk.manager->SetAllColor(h, Effekseer::Color(
			static_cast<uint8_t>(std::clamp(r, 0.0f, 1.0f) * 255.0f),
			static_cast<uint8_t>(std::clamp(g, 0.0f, 1.0f) * 255.0f),
			static_cast<uint8_t>(std::clamp(b, 0.0f, 1.0f) * 255.0f),
			static_cast<uint8_t>(std::clamp(a, 0.0f, 1.0f) * 255.0f)));
	g_efk.active_handles.push_back({h, x, y, z, scroll_world != 0});
	return static_cast<int>(h);
}

EMSCRIPTEN_KEEPALIVE void sc_efk_set_pos(int handle, float x, float y, float z) {
	if (!g_efk.ready || handle < 0) return;
	if (g_efk.manager->Exists(handle)) g_efk.manager->SetLocation(handle, x, y, z);
	for (auto &e : g_efk.active_handles) {
		if (e.handle == handle) { e.x = x; e.y = y; e.z = z; break; }
	}
}

EMSCRIPTEN_KEEPALIVE void sc_efk_stop(int handle) {
	if (!g_efk.ready || handle < 0) return;
	if (g_efk.manager->Exists(handle)) g_efk.manager->StopEffect(handle);
}

EMSCRIPTEN_KEEPALIVE void sc_efk_spawn_burst(float x, float y, float z, float r, float g, float b,
		int count, float speed, int scroll_world) {
	count = std::clamp(count, 1, 56);
	for (int i = 0; i < count; ++i) {
		if (g_efk.sparks.size() >= 520) g_efk.sparks.erase(g_efk.sparks.begin());
		float th = rand_range(0, 6.2831853f), ph = rand_range(-0.35f, 1.25f);
		float spd = speed * rand_range(0.45f, 1.15f);
		g_efk.sparks.push_back({
				x + rand_range(-0.18f, 0.18f), y + rand_range(-0.12f, 0.22f), z + rand_range(-0.18f, 0.18f),
				std::cos(th) * std::cos(ph) * spd, std::sin(ph) * spd + speed * 0.25f, std::sin(th) * std::cos(ph) * spd,
				0.0f, rand_range(0.32f, 0.72f), rand_range(0.14f, 0.34f), r, g, b, scroll_world != 0, true});
	}
}

EMSCRIPTEN_KEEPALIVE void sc_efk_spawn_shockwave(float x, float y, float z, float r, float g, float b, float radius) {
	float spd = std::max(3.5f, radius * 3.2f);
	for (int i = 0; i < 22; ++i) {
		if (g_efk.sparks.size() >= 520) g_efk.sparks.erase(g_efk.sparks.begin());
		float ang = 6.2831853f * i / 22.0f;
		g_efk.sparks.push_back({
				x + std::cos(ang) * 0.35f, y + 0.55f, z + std::sin(ang) * 0.35f,
				std::cos(ang) * spd, 1.2f, std::sin(ang) * spd,
				0.0f, 0.42f, 0.32f, r, g, b, false, false});
	}
}

EMSCRIPTEN_KEEPALIVE void sc_efk_step(float dt, float scroll_speed, float cx, float cy, float cz, float fx, float fy, float fz) {
	if (!g_efk.ready || dt <= 0.0f) return;
	float cdt = std::min(dt, 0.05f);

	for (int i = static_cast<int>(g_efk.active_handles.size()) - 1; i >= 0; --i) {
		auto &e = g_efk.active_handles[i];
		if (!g_efk.manager->Exists(e.handle)) {
			g_efk.active_handles.erase(g_efk.active_handles.begin() + i);
			continue;
		}
		if (e.scroll_world && scroll_speed != 0.0f) {
			e.z += scroll_speed * cdt;
			g_efk.manager->SetLocation(e.handle, e.x, e.y, e.z);
			if (e.z > 24.0f) {
				g_efk.manager->StopEffect(e.handle);
				g_efk.active_handles.erase(g_efk.active_handles.begin() + i);
			}
		}
	}

	g_efk.manager->Update(cdt * 60.0f);
	g_efk.frame_particles.clear();
	Effekseer::Manager::DrawParameter dp;
	dp.CameraPosition = Effekseer::Vector3D(cx, cy, cz);
	dp.CameraFrontDirection = Effekseer::Vector3D(fx, fy, fz);
	dp.IsSortingEffectsEnabled = false;
	g_efk.manager->Draw(dp);
	g_efk.efk_rendered_count = static_cast<int>(g_efk.frame_particles.size());

	for (int i = static_cast<int>(g_efk.sparks.size()) - 1; i >= 0; --i) {
		auto &sp = g_efk.sparks[i];
		sp.age += cdt;
		if (sp.age >= sp.max_age) { g_efk.sparks.erase(g_efk.sparks.begin() + i); continue; }
		if (sp.gravity) sp.vy -= 18.0f * cdt;
		sp.x += sp.vx * cdt; sp.y += sp.vy * cdt; sp.z += sp.vz * cdt + (sp.scroll_world ? scroll_speed * cdt : 0.0f);
		if (sp.y < 0.06f) { sp.y = 0.06f; sp.vy = std::fabs(sp.vy) * 0.35f; }
		float lr = 1.0f - sp.age / sp.max_age;
		g_efk.frame_particles.push_back({sp.x, sp.y, sp.z, std::max(0.04f, sp.base_scale * lr), sp.r, sp.g, sp.b, lr});
	}
}

EMSCRIPTEN_KEEPALIVE void sc_efk_clear() {
	if (g_efk.ready) g_efk.manager->StopAllEffects();
	g_efk.active_handles.clear();
	g_efk.sparks.clear();
	g_efk.frame_particles.clear();
	g_efk.efk_rendered_count = 0;
}

EMSCRIPTEN_KEEPALIVE int sc_efk_loaded_count() { return static_cast<int>(g_efk.effects.size()); }
EMSCRIPTEN_KEEPALIVE int sc_efk_instance_count() { return g_efk.ready ? static_cast<int>(g_efk.manager->GetTotalInstanceCount()) : 0; }
EMSCRIPTEN_KEEPALIVE int sc_efk_rendered_count() { return g_efk.efk_rendered_count; }
EMSCRIPTEN_KEEPALIVE int sc_efk_particle_count() { return static_cast<int>(g_efk.frame_particles.size()); }
EMSCRIPTEN_KEEPALIVE const float *sc_efk_particles_ptr() {
	return g_efk.frame_particles.empty() ? nullptr : reinterpret_cast<const float *>(g_efk.frame_particles.data());
}

// -------- RECAST NAVIGATION + DETOUR CROWD API --------
EMSCRIPTEN_KEEPALIVE int sc_recast_rebuild(const float *boxes, int box_count) {
	auto t0 = std::chrono::steady_clock::now();
	if (g_recast.crowd) {
		for (int i = 0; i < RecastState::MAX_AGENTS; ++i) {
			auto &a = g_recast.agents[i];
			if (a.crowd_id >= 0) {
				const dtCrowdAgent *ca = g_recast.crowd->getAgent(a.crowd_id);
				if (ca && ca->active) {
					std::memcpy(a.pos, ca->npos, sizeof(a.pos));
					std::memcpy(a.vel, ca->vel, sizeof(a.vel));
				}
			}
		}
	}

	std::vector<float> verts;
	std::vector<int> tris;
	verts.reserve(512); tris.reserve(512);
	append_quad(verts, tris,
			RecastState::BMIN_X, 0, RecastState::BMAX_Z,
			RecastState::BMAX_X, 0, RecastState::BMAX_Z,
			RecastState::BMAX_X, 0, RecastState::BMIN_Z,
			RecastState::BMIN_X, 0, RecastState::BMIN_Z);

	for (int i = 0; i < box_count; ++i) {
		float cx = boxes[i * 6 + 0], cy = boxes[i * 6 + 1], cz = boxes[i * 6 + 2];
		float hx = boxes[i * 6 + 3], hy = boxes[i * 6 + 4], hz = boxes[i * 6 + 5];
		if (cz + hz < RecastState::BMIN_Z || cz - hz > RecastState::BMAX_Z) continue;
		float top_y = std::max(cy + hy, 2.6f);
		append_box(verts, tris, cx, top_y * 0.5f, cz, hx, top_y * 0.5f, hz);
	}

	int nverts = static_cast<int>(verts.size() / 3), ntris = static_cast<int>(tris.size() / 3);
	rcConfig cfg{};
	cfg.cs = 0.45f; cfg.ch = 0.35f;
	cfg.walkableSlopeAngle = 45.0f;
	cfg.walkableHeight = static_cast<int>(std::ceil(1.8f / cfg.ch));
	cfg.walkableClimb = static_cast<int>(std::floor(0.5f / cfg.ch));
	cfg.walkableRadius = static_cast<int>(std::ceil(0.45f / cfg.cs));
	cfg.maxEdgeLen = static_cast<int>(12.0f / cfg.cs);
	cfg.maxSimplificationError = 1.3f;
	cfg.minRegionArea = 4; cfg.mergeRegionArea = 16; cfg.maxVertsPerPoly = 6;
	cfg.detailSampleDist = 6.0f * cfg.cs; cfg.detailSampleMaxError = 1.0f * cfg.ch;
	cfg.bmin[0] = RecastState::BMIN_X; cfg.bmin[1] = RecastState::BMIN_Y; cfg.bmin[2] = RecastState::BMIN_Z;
	cfg.bmax[0] = RecastState::BMAX_X; cfg.bmax[1] = RecastState::BMAX_Y; cfg.bmax[2] = RecastState::BMAX_Z;
	rcCalcGridSize(cfg.bmin, cfg.bmax, cfg.cs, &cfg.width, &cfg.height);

	rcHeightfield *solid = rcAllocHeightfield();
	if (!solid || !rcCreateHeightfield(&g_recast.ctx, *solid, cfg.width, cfg.height, cfg.bmin, cfg.bmax, cfg.cs, cfg.ch)) {
		rcFreeHeightField(solid); return 0;
	}
	std::vector<unsigned char> triareas(ntris, 0);
	rcMarkWalkableTriangles(&g_recast.ctx, cfg.walkableSlopeAngle, verts.data(), nverts, tris.data(), ntris, triareas.data());
	for (int t = 0; t < ntris; ++t) {
		float ay = (verts[tris[t * 3] * 3 + 1] + verts[tris[t * 3 + 1] * 3 + 1] + verts[tris[t * 3 + 2] * 3 + 1]) / 3.0f;
		if (ay > 0.6f) triareas[t] = RC_NULL_AREA;
	}
	if (!rcRasterizeTriangles(&g_recast.ctx, verts.data(), nverts, tris.data(), triareas.data(), ntris, *solid, cfg.walkableClimb)) {
		rcFreeHeightField(solid); return 0;
	}
	rcFilterLowHangingWalkableObstacles(&g_recast.ctx, cfg.walkableClimb, *solid);
	rcFilterLedgeSpans(&g_recast.ctx, cfg.walkableHeight, cfg.walkableClimb, *solid);
	rcFilterWalkableLowHeightSpans(&g_recast.ctx, cfg.walkableHeight, *solid);

	rcCompactHeightfield *chf = rcAllocCompactHeightfield();
	if (!chf || !rcBuildCompactHeightfield(&g_recast.ctx, cfg.walkableHeight, cfg.walkableClimb, *solid, *chf)) {
		rcFreeCompactHeightfield(chf); rcFreeHeightField(solid); return 0;
	}
	rcFreeHeightField(solid);
	if (!rcErodeWalkableArea(&g_recast.ctx, cfg.walkableRadius, *chf) ||
			!rcBuildDistanceField(&g_recast.ctx, *chf) ||
			!rcBuildRegions(&g_recast.ctx, *chf, 0, cfg.minRegionArea, cfg.mergeRegionArea)) {
		rcFreeCompactHeightfield(chf); return 0;
	}
	rcContourSet *cset = rcAllocContourSet();
	if (!cset || !rcBuildContours(&g_recast.ctx, *chf, cfg.maxSimplificationError, cfg.maxEdgeLen, *cset)) {
		rcFreeContourSet(cset); rcFreeCompactHeightfield(chf); return 0;
	}
	rcPolyMesh *pmesh = rcAllocPolyMesh();
	if (!pmesh || !rcBuildPolyMesh(&g_recast.ctx, *cset, cfg.maxVertsPerPoly, *pmesh)) {
		rcFreePolyMesh(pmesh); rcFreeContourSet(cset); rcFreeCompactHeightfield(chf); return 0;
	}
	rcPolyMeshDetail *dmesh = rcAllocPolyMeshDetail();
	if (!dmesh || !rcBuildPolyMeshDetail(&g_recast.ctx, *pmesh, *chf, cfg.detailSampleDist, cfg.detailSampleMaxError, *dmesh)) {
		rcFreePolyMeshDetail(dmesh); rcFreePolyMesh(pmesh); rcFreeContourSet(cset); rcFreeCompactHeightfield(chf); return 0;
	}
	rcFreeContourSet(cset); rcFreeCompactHeightfield(chf);

	for (int i = 0; i < pmesh->npolys; ++i)
		if (pmesh->areas[i] == RC_WALKABLE_AREA) pmesh->flags[i] = 1;

	g_recast.debug_edges.clear();
	g_recast.poly_count = pmesh->npolys;
	int nvp = pmesh->nvp;
	for (int i = 0; i < pmesh->npolys; ++i) {
		const unsigned short *p = &pmesh->polys[i * nvp * 2];
		for (int j = 0; j < nvp; ++j) {
			if (p[j] == RC_MESH_NULL_IDX) break;
			int nj = (j + 1 < nvp && p[j + 1] != RC_MESH_NULL_IDX) ? j + 1 : 0;
			const unsigned short *va = &pmesh->verts[p[j] * 3];
			const unsigned short *vb = &pmesh->verts[p[nj] * 3];
			g_recast.debug_edges.insert(g_recast.debug_edges.end(), {
					pmesh->bmin[0] + va[0] * pmesh->cs, pmesh->bmin[1] + va[1] * pmesh->ch + 0.09f, pmesh->bmin[2] + va[2] * pmesh->cs,
					pmesh->bmin[0] + vb[0] * pmesh->cs, pmesh->bmin[1] + vb[1] * pmesh->ch + 0.09f, pmesh->bmin[2] + vb[2] * pmesh->cs});
		}
	}

	dtNavMeshCreateParams params{};
	params.verts = pmesh->verts; params.vertCount = pmesh->nverts;
	params.polys = pmesh->polys; params.polyAreas = pmesh->areas; params.polyFlags = pmesh->flags;
	params.polyCount = pmesh->npolys; params.nvp = pmesh->nvp;
	params.detailMeshes = dmesh->meshes; params.detailVerts = dmesh->verts; params.detailVertsCount = dmesh->nverts;
	params.detailTris = dmesh->tris; params.detailTriCount = dmesh->ntris;
	params.walkableHeight = 1.8f; params.walkableRadius = 0.45f; params.walkableClimb = 0.5f;
	rcVcopy(params.bmin, pmesh->bmin); rcVcopy(params.bmax, pmesh->bmax);
	params.cs = cfg.cs; params.ch = cfg.ch; params.buildBvTree = true;

	unsigned char *nav_data = nullptr; int nav_size = 0;
	bool ok = dtCreateNavMeshData(&params, &nav_data, &nav_size);
	rcFreePolyMeshDetail(dmesh); rcFreePolyMesh(pmesh);
	if (!ok || !nav_data) return 0;

	dtNavMesh *nm = dtAllocNavMesh();
	if (!nm || dtStatusFailed(nm->init(nav_data, nav_size, DT_TILE_FREE_DATA))) {
		dtFree(nav_data); dtFreeNavMesh(nm); return 0;
	}
	dtNavMeshQuery *nq = dtAllocNavMeshQuery();
	if (!nq || dtStatusFailed(nq->init(nm, 512))) { dtFreeNavMeshQuery(nq); dtFreeNavMesh(nm); return 0; }
	dtCrowd *cr = dtAllocCrowd();
	if (!cr || !cr->init(RecastState::MAX_AGENTS, 0.55f, nm)) { dtFreeCrowd(cr); dtFreeNavMeshQuery(nq); dtFreeNavMesh(nm); return 0; }

	g_recast.cleanup();
	g_recast.nav_mesh = nm; g_recast.nav_query = nq; g_recast.crowd = cr;

	dtQueryFilter filter; filter.setIncludeFlags(0xFFFF); filter.setExcludeFlags(0);
	const float ext[3] = {4.0f, 3.0f, 6.0f};
	for (int i = 0; i < RecastState::MAX_AGENTS; ++i) {
		auto &a = g_recast.agents[i];
		dtPolyRef sref = 0; float npos[3] = {a.pos[0], a.pos[1], a.pos[2]};
		g_recast.nav_query->findNearestPoly(a.pos, ext, &filter, &sref, npos);
		dtCrowdAgentParams ap{};
		ap.radius = a.radius; ap.height = 1.8f; ap.maxAcceleration = a.max_accel; ap.maxSpeed = a.max_speed;
		ap.collisionQueryRange = ap.radius * 8.0f; ap.pathOptimizationRange = ap.radius * 24.0f;
		ap.updateFlags = DT_CROWD_ANTICIPATE_TURNS | DT_CROWD_OPTIMIZE_VIS | DT_CROWD_OPTIMIZE_TOPO | DT_CROWD_OBSTACLE_AVOIDANCE | DT_CROWD_SEPARATION;
		ap.obstacleAvoidanceType = 3; ap.separationWeight = 2.0f;
		a.crowd_id = g_recast.crowd->addAgent(npos, &ap);
		if (a.crowd_id >= 0) {
			dtPolyRef tref = 0; float ntgt[3] = {a.target[0], a.target[1], a.target[2]};
			if (dtStatusSucceed(g_recast.nav_query->findNearestPoly(a.target, ext, &filter, &tref, ntgt)) && tref)
				g_recast.crowd->requestMoveTarget(a.crowd_id, tref, ntgt);
		}
	}

	auto t1 = std::chrono::steady_clock::now();
	g_recast.last_build_ms = std::chrono::duration<float, std::milli>(t1 - t0).count();
	return 1;
}

EMSCRIPTEN_KEEPALIVE void sc_recast_set_target(int idx, float x, float y, float z) {
	if (idx < 0 || idx >= RecastState::MAX_AGENTS) return;
	auto &a = g_recast.agents[idx];
	a.target[0] = std::clamp(x, RecastState::BMIN_X + 0.6f, RecastState::BMAX_X - 0.6f);
	a.target[1] = 0.0f;
	a.target[2] = std::clamp(z, RecastState::BMIN_Z + 1.0f, RecastState::BMAX_Z - 1.0f);
	if (g_recast.crowd && g_recast.nav_query && a.crowd_id >= 0) {
		const dtQueryFilter *f = g_recast.crowd->getFilter(0);
		const float ext[3] = {4.0f, 3.0f, 6.0f};
		dtPolyRef ref = 0; float nt[3] = {a.target[0], a.target[1], a.target[2]};
		if (dtStatusSucceed(g_recast.nav_query->findNearestPoly(a.target, ext, f, &ref, nt)) && ref)
			g_recast.crowd->requestMoveTarget(a.crowd_id, ref, nt);
	}
}

EMSCRIPTEN_KEEPALIVE void sc_recast_teleport(int idx, float x, float y, float z) {
	if (idx < 0 || idx >= RecastState::MAX_AGENTS) return;
	auto &a = g_recast.agents[idx];
	a.pos[0] = std::clamp(x, RecastState::BMIN_X + 0.6f, RecastState::BMAX_X - 0.6f);
	a.pos[1] = 0.0f;
	a.pos[2] = std::clamp(z, RecastState::BMIN_Z + 1.0f, RecastState::BMAX_Z - 1.0f);
	a.vel[0] = a.vel[1] = a.vel[2] = 0.0f;
}

EMSCRIPTEN_KEEPALIVE void sc_recast_step(float dt) {
	if (!g_recast.crowd || dt <= 0.0f) return;
	g_recast.crowd->update(std::min(dt, 0.05f), nullptr);
	g_recast.path_edges.clear();
	for (int i = 0; i < RecastState::MAX_AGENTS; ++i) {
		auto &a = g_recast.agents[i];
		if (a.crowd_id < 0) continue;
		const dtCrowdAgent *ca = g_recast.crowd->getAgent(a.crowd_id);
		if (!ca || !ca->active) continue;
		std::memcpy(a.pos, ca->npos, sizeof(a.pos));
		std::memcpy(a.vel, ca->vel, sizeof(a.vel));

		float px = ca->npos[0], py = ca->npos[1] + 0.35f, pz = ca->npos[2];
		for (int c = 0; c < ca->ncorners; ++c) {
			float nx = ca->cornerVerts[c * 3 + 0], ny = ca->cornerVerts[c * 3 + 1] + 0.35f, nz = ca->cornerVerts[c * 3 + 2];
			g_recast.path_edges.insert(g_recast.path_edges.end(), {px, py, pz, nx, ny, nz});
			px = nx; py = ny; pz = nz;
		}
		g_recast.path_edges.insert(g_recast.path_edges.end(), {px, py, pz, a.target[0], 0.35f, a.target[2]});
	}
}

EMSCRIPTEN_KEEPALIVE float sc_recast_agent_x(int idx) { return (idx >= 0 && idx < RecastState::MAX_AGENTS) ? g_recast.agents[idx].pos[0] : 0.0f; }
EMSCRIPTEN_KEEPALIVE float sc_recast_agent_z(int idx) { return (idx >= 0 && idx < RecastState::MAX_AGENTS) ? g_recast.agents[idx].pos[2] : 0.0f; }
EMSCRIPTEN_KEEPALIVE float sc_recast_agent_vx(int idx) { return (idx >= 0 && idx < RecastState::MAX_AGENTS) ? g_recast.agents[idx].vel[0] : 0.0f; }
EMSCRIPTEN_KEEPALIVE int sc_recast_poly_count() { return g_recast.poly_count; }
EMSCRIPTEN_KEEPALIVE float sc_recast_last_ms() { return g_recast.last_build_ms; }
EMSCRIPTEN_KEEPALIVE int sc_recast_debug_edge_floats() { return static_cast<int>(g_recast.debug_edges.size()); }
EMSCRIPTEN_KEEPALIVE const float *sc_recast_debug_edges_ptr() { return g_recast.debug_edges.empty() ? nullptr : g_recast.debug_edges.data(); }
EMSCRIPTEN_KEEPALIVE int sc_recast_path_edge_floats() { return static_cast<int>(g_recast.path_edges.size()); }
EMSCRIPTEN_KEEPALIVE const float *sc_recast_path_edges_ptr() { return g_recast.path_edges.empty() ? nullptr : g_recast.path_edges.data(); }

} // extern "C"
