#include "subway_recast_crowd.h"

#include <DetourCommon.h>
#include <DetourCrowd.h>
#include <DetourNavMesh.h>
#include <DetourNavMeshBuilder.h>
#include <DetourNavMeshQuery.h>
#include <Recast.h>

#include <godot_cpp/core/class_db.hpp>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstring>
#include <vector>

using namespace godot;

namespace subway {

struct DesiredAgentState {
	float pos[3] = {0.0f, 0.0f, 4.2f};
	float target[3] = {0.0f, 0.0f, 4.2f};
	float vel[3] = {0.0f, 0.0f, 0.0f};
	float radius = 0.42f;
	float max_speed = 16.0f;
	float max_accel = 42.0f;
	int crowd_id = -1;
};

struct RecastCrowdImpl {
	static constexpr int MAX_AGENTS = 5; // 0: Guard, 1: Bulldog, 2..4: Patrol Drones
	static constexpr float BMIN_X = -6.2f;
	static constexpr float BMAX_X = 6.2f;
	static constexpr float BMIN_Y = -0.5f;
	static constexpr float BMAX_Y = 4.5f;
	static constexpr float BMIN_Z = -44.0f;
	static constexpr float BMAX_Z = 20.0f;

	rcContext ctx;
	dtNavMesh *nav_mesh = nullptr;
	dtNavMeshQuery *nav_query = nullptr;
	dtCrowd *crowd = nullptr;

	std::vector<DesiredAgentState> agents;
	std::vector<Vector3> debug_edges;
	int poly_count = 0;
	float last_build_ms = 0.0f;

	RecastCrowdImpl() {
		agents.resize(MAX_AGENTS);
		// 0: Inspector Guard (left flank)
		agents[0].pos[0] = -1.45f;
		agents[0].pos[2] = 4.2f;
		agents[0].target[0] = -1.45f;
		agents[0].target[2] = 4.2f;
		agents[0].radius = 0.45f;
		agents[0].max_speed = 16.0f;
		agents[0].max_accel = 48.0f;

		// 1: Bulldog (right flank)
		agents[1].pos[0] = 1.45f;
		agents[1].pos[2] = 4.5f;
		agents[1].target[0] = 1.45f;
		agents[1].target[2] = 4.5f;
		agents[1].radius = 0.36f;
		agents[1].max_speed = 18.0f;
		agents[1].max_accel = 54.0f;

		// 2..4: Patrol Drones weaving along the corridor
		for (int i = 2; i < MAX_AGENTS; ++i) {
			float lane_x = (i - 3) * 3.2f;
			agents[i].pos[0] = lane_x;
			agents[i].pos[2] = -10.0f - (i - 2) * 10.0f;
			agents[i].target[0] = lane_x;
			agents[i].target[2] = agents[i].pos[2];
			agents[i].radius = 0.38f;
			agents[i].max_speed = 14.5f;
			agents[i].max_accel = 38.0f;
		}
	}

	~RecastCrowdImpl() {
		cleanup_nav();
	}

	void cleanup_nav() {
		if (crowd) {
			dtFreeCrowd(crowd);
			crowd = nullptr;
		}
		if (nav_query) {
			dtFreeNavMeshQuery(nav_query);
			nav_query = nullptr;
		}
		if (nav_mesh) {
			dtFreeNavMesh(nav_mesh);
			nav_mesh = nullptr;
		}
		for (auto &a : agents) {
			a.crowd_id = -1;
		}
	}

	static void append_quad(std::vector<float> &verts, std::vector<int> &tris,
			float x0, float y0, float z0,
			float x1, float y1, float z1,
			float x2, float y2, float z2,
			float x3, float y3, float z3) {
		int base = static_cast<int>(verts.size() / 3);
		verts.insert(verts.end(), {x0, y0, z0, x1, y1, z1, x2, y2, z2, x3, y3, z3});
		tris.insert(tris.end(), {base, base + 1, base + 2, base, base + 2, base + 3});
	}

	static void append_box(std::vector<float> &verts, std::vector<int> &tris,
			float cx, float cy, float cz, float hx, float hy, float hz) {
		const float x0 = cx - hx;
		const float x1 = cx + hx;
		const float y0 = cy - hy;
		const float y1 = cy + hy;
		const float z0 = cz - hz;
		const float z1 = cz + hz;

		// Top (+Y)
		append_quad(verts, tris, x0, y1, z1, x1, y1, z1, x1, y1, z0, x0, y1, z0);
		// Front (+Z)
		append_quad(verts, tris, x0, y0, z1, x1, y0, z1, x1, y1, z1, x0, y1, z1);
		// Back (-Z)
		append_quad(verts, tris, x1, y0, z0, x0, y0, z0, x0, y1, z0, x1, y1, z0);
		// Left (-X)
		append_quad(verts, tris, x0, y0, z0, x0, y0, z1, x0, y1, z1, x0, y1, z0);
		// Right (+X)
		append_quad(verts, tris, x1, y0, z1, x1, y0, z0, x1, y1, z0, x1, y1, z1);
	}
};

} // namespace subway

SubwayRecastCrowd::SubwayRecastCrowd() :
		impl(std::make_unique<subway::RecastCrowdImpl>()) {
}

SubwayRecastCrowd::~SubwayRecastCrowd() = default;

bool SubwayRecastCrowd::rebuild_navmesh(const PackedFloat32Array &obstacle_boxes) {
	auto t0 = std::chrono::steady_clock::now();

	// Capture live crowd positions before rebuilding navmesh
	if (impl->crowd) {
		for (auto &a : impl->agents) {
			if (a.crowd_id >= 0) {
				const dtCrowdAgent *ca = impl->crowd->getAgent(a.crowd_id);
				if (ca && ca->active) {
					a.pos[0] = ca->npos[0];
					a.pos[1] = ca->npos[1];
					a.pos[2] = ca->npos[2];
					a.vel[0] = ca->vel[0];
					a.vel[1] = ca->vel[1];
					a.vel[2] = ca->vel[2];
				}
			}
		}
	}

	// Build corridor triangle soup: walkable floor + blocking obstacles
	std::vector<float> verts;
	std::vector<int> tris;
	verts.reserve(512);
	tris.reserve(512);

	// Walkable subway corridor floor (CCW upward normal +Y)
	subway::RecastCrowdImpl::append_quad(
			verts, tris,
			subway::RecastCrowdImpl::BMIN_X, 0.0f, subway::RecastCrowdImpl::BMAX_Z,
			subway::RecastCrowdImpl::BMAX_X, 0.0f, subway::RecastCrowdImpl::BMAX_Z,
			subway::RecastCrowdImpl::BMAX_X, 0.0f, subway::RecastCrowdImpl::BMIN_Z,
			subway::RecastCrowdImpl::BMIN_X, 0.0f, subway::RecastCrowdImpl::BMIN_Z);

	const int box_count = static_cast<int>(obstacle_boxes.size() / 6);
	const float *ptr = obstacle_boxes.ptr();
	for (int i = 0; i < box_count; ++i) {
		float cx = ptr[i * 6 + 0];
		float cy = ptr[i * 6 + 1];
		float cz = ptr[i * 6 + 2];
		float hx = ptr[i * 6 + 3];
		float hy = ptr[i * 6 + 4];
		float hz = ptr[i * 6 + 5];

		if (cz + hz < subway::RecastCrowdImpl::BMIN_Z || cz - hz > subway::RecastCrowdImpl::BMAX_Z) {
			continue;
		}
		// Inflate obstacles slightly vertically so Recast carves clean unwalkable cutouts around trains/barriers
		float top_y = std::max(cy + hy, 2.6f);
		float box_hy = top_y * 0.5f;
		subway::RecastCrowdImpl::append_box(verts, tris, cx, box_hy, cz, hx, box_hy, hz);
	}

	const int nverts = static_cast<int>(verts.size() / 3);
	const int ntris = static_cast<int>(tris.size() / 3);

	rcConfig cfg;
	std::memset(&cfg, 0, sizeof(cfg));
	cfg.cs = 0.45f;
	cfg.ch = 0.35f;
	cfg.walkableSlopeAngle = 45.0f;
	cfg.walkableHeight = static_cast<int>(std::ceil(1.8f / cfg.ch));
	cfg.walkableClimb = static_cast<int>(std::floor(0.5f / cfg.ch));
	cfg.walkableRadius = static_cast<int>(std::ceil(0.45f / cfg.cs));
	cfg.maxEdgeLen = static_cast<int>(12.0f / cfg.cs);
	cfg.maxSimplificationError = 1.3f;
	cfg.minRegionArea = 4;
	cfg.mergeRegionArea = 16;
	cfg.maxVertsPerPoly = 6;
	cfg.detailSampleDist = 6.0f * cfg.cs;
	cfg.detailSampleMaxError = 1.0f * cfg.ch;

	cfg.bmin[0] = subway::RecastCrowdImpl::BMIN_X;
	cfg.bmin[1] = subway::RecastCrowdImpl::BMIN_Y;
	cfg.bmin[2] = subway::RecastCrowdImpl::BMIN_Z;
	cfg.bmax[0] = subway::RecastCrowdImpl::BMAX_X;
	cfg.bmax[1] = subway::RecastCrowdImpl::BMAX_Y;
	cfg.bmax[2] = subway::RecastCrowdImpl::BMAX_Z;
	rcCalcGridSize(cfg.bmin, cfg.bmax, cfg.cs, &cfg.width, &cfg.height);

	rcHeightfield *solid = rcAllocHeightfield();
	if (!solid || !rcCreateHeightfield(&impl->ctx, *solid, cfg.width, cfg.height, cfg.bmin, cfg.bmax, cfg.cs, cfg.ch)) {
		rcFreeHeightField(solid);
		return false;
	}

	std::vector<unsigned char> triareas(static_cast<size_t>(ntris), 0);
	rcMarkWalkableTriangles(&impl->ctx, cfg.walkableSlopeAngle, verts.data(), nverts, tris.data(), ntris, triareas.data());
	// Mark obstacle top faces (> 0.6m) unwalkable so crowd agents steer AROUND trains instead of teleporting on top
	for (int t = 0; t < ntris; ++t) {
		int i0 = tris[t * 3 + 0];
		int i1 = tris[t * 3 + 1];
		int i2 = tris[t * 3 + 2];
		float avg_y = (verts[i0 * 3 + 1] + verts[i1 * 3 + 1] + verts[i2 * 3 + 1]) / 3.0f;
		if (avg_y > 0.6f) {
			triareas[t] = RC_NULL_AREA;
		}
	}

	if (!rcRasterizeTriangles(&impl->ctx, verts.data(), nverts, tris.data(), triareas.data(), ntris, *solid, cfg.walkableClimb)) {
		rcFreeHeightField(solid);
		return false;
	}

	rcFilterLowHangingWalkableObstacles(&impl->ctx, cfg.walkableClimb, *solid);
	rcFilterLedgeSpans(&impl->ctx, cfg.walkableHeight, cfg.walkableClimb, *solid);
	rcFilterWalkableLowHeightSpans(&impl->ctx, cfg.walkableHeight, *solid);

	rcCompactHeightfield *chf = rcAllocCompactHeightfield();
	if (!chf || !rcBuildCompactHeightfield(&impl->ctx, cfg.walkableHeight, cfg.walkableClimb, *solid, *chf)) {
		rcFreeCompactHeightfield(chf);
		rcFreeHeightField(solid);
		return false;
	}
	rcFreeHeightField(solid);
	solid = nullptr;

	if (!rcErodeWalkableArea(&impl->ctx, cfg.walkableRadius, *chf) ||
			!rcBuildDistanceField(&impl->ctx, *chf) ||
			!rcBuildRegions(&impl->ctx, *chf, 0, cfg.minRegionArea, cfg.mergeRegionArea)) {
		rcFreeCompactHeightfield(chf);
		return false;
	}

	rcContourSet *cset = rcAllocContourSet();
	if (!cset || !rcBuildContours(&impl->ctx, *chf, cfg.maxSimplificationError, cfg.maxEdgeLen, *cset)) {
		rcFreeContourSet(cset);
		rcFreeCompactHeightfield(chf);
		return false;
	}

	rcPolyMesh *pmesh = rcAllocPolyMesh();
	if (!pmesh || !rcBuildPolyMesh(&impl->ctx, *cset, cfg.maxVertsPerPoly, *pmesh)) {
		rcFreePolyMesh(pmesh);
		rcFreeContourSet(cset);
		rcFreeCompactHeightfield(chf);
		return false;
	}

	rcPolyMeshDetail *dmesh = rcAllocPolyMeshDetail();
	if (!dmesh || !rcBuildPolyMeshDetail(&impl->ctx, *pmesh, *chf, cfg.detailSampleDist, cfg.detailSampleMaxError, *dmesh)) {
		rcFreePolyMeshDetail(dmesh);
		rcFreePolyMesh(pmesh);
		rcFreeContourSet(cset);
		rcFreeCompactHeightfield(chf);
		return false;
	}
	rcFreeContourSet(cset);
	rcFreeCompactHeightfield(chf);

	for (int i = 0; i < pmesh->npolys; ++i) {
		if (pmesh->areas[i] == RC_WALKABLE_AREA) {
			pmesh->flags[i] = 1;
		}
	}

	// Cache debug wireframe edges for the F3 Tech Overlay
	impl->debug_edges.clear();
	impl->poly_count = pmesh->npolys;
	const int nvp = pmesh->nvp;
	for (int i = 0; i < pmesh->npolys; ++i) {
		const unsigned short *p = &pmesh->polys[i * nvp * 2];
		for (int j = 0; j < nvp; ++j) {
			if (p[j] == RC_MESH_NULL_IDX) {
				break;
			}
			int next_j = (j + 1 < nvp && p[j + 1] != RC_MESH_NULL_IDX) ? j + 1 : 0;
			const unsigned short *va = &pmesh->verts[p[j] * 3];
			const unsigned short *vb = &pmesh->verts[p[next_j] * 3];
			Vector3 a(
					pmesh->bmin[0] + va[0] * pmesh->cs,
					pmesh->bmin[1] + va[1] * pmesh->ch + 0.08f,
					pmesh->bmin[2] + va[2] * pmesh->cs);
			Vector3 b(
					pmesh->bmin[0] + vb[0] * pmesh->cs,
					pmesh->bmin[1] + vb[1] * pmesh->ch + 0.08f,
					pmesh->bmin[2] + vb[2] * pmesh->cs);
			impl->debug_edges.push_back(a);
			impl->debug_edges.push_back(b);
		}
	}

	dtNavMeshCreateParams params;
	std::memset(&params, 0, sizeof(params));
	params.verts = pmesh->verts;
	params.vertCount = pmesh->nverts;
	params.polys = pmesh->polys;
	params.polyAreas = pmesh->areas;
	params.polyFlags = pmesh->flags;
	params.polyCount = pmesh->npolys;
	params.nvp = pmesh->nvp;
	params.detailMeshes = dmesh->meshes;
	params.detailVerts = dmesh->verts;
	params.detailVertsCount = dmesh->nverts;
	params.detailTris = dmesh->tris;
	params.detailTriCount = dmesh->ntris;
	params.walkableHeight = 1.8f;
	params.walkableRadius = 0.45f;
	params.walkableClimb = 0.5f;
	rcVcopy(params.bmin, pmesh->bmin);
	rcVcopy(params.bmax, pmesh->bmax);
	params.cs = cfg.cs;
	params.ch = cfg.ch;
	params.buildBvTree = true;

	unsigned char *nav_data = nullptr;
	int nav_data_size = 0;
	bool ok = dtCreateNavMeshData(&params, &nav_data, &nav_data_size);
	rcFreePolyMeshDetail(dmesh);
	rcFreePolyMesh(pmesh);

	if (!ok || !nav_data) {
		return false;
	}

	dtNavMesh *new_nav = dtAllocNavMesh();
	if (!new_nav || dtStatusFailed(new_nav->init(nav_data, nav_data_size, DT_TILE_FREE_DATA))) {
		dtFree(nav_data);
		dtFreeNavMesh(new_nav);
		return false;
	}

	dtNavMeshQuery *new_query = dtAllocNavMeshQuery();
	if (!new_query || dtStatusFailed(new_query->init(new_nav, 512))) {
		dtFreeNavMeshQuery(new_query);
		dtFreeNavMesh(new_nav);
		return false;
	}

	dtCrowd *new_crowd = dtAllocCrowd();
	if (!new_crowd || !new_crowd->init(subway::RecastCrowdImpl::MAX_AGENTS, 0.55f, new_nav)) {
		dtFreeCrowd(new_crowd);
		dtFreeNavMeshQuery(new_query);
		dtFreeNavMesh(new_nav);
		return false;
	}

	// Swap in the new Recast/Detour/Crowd objects cleanly
	impl->cleanup_nav();
	impl->nav_mesh = new_nav;
	impl->nav_query = new_query;
	impl->crowd = new_crowd;

	dtQueryFilter filter;
	filter.setIncludeFlags(0xFFFF);
	filter.setExcludeFlags(0);
	const float ext[3] = {4.0f, 3.0f, 6.0f};

	// Re-add agents at their nearest walkable polygons and re-issue targets
	for (auto &a : impl->agents) {
		dtPolyRef start_ref = 0;
		float nearest_pos[3] = {a.pos[0], a.pos[1], a.pos[2]};
		impl->nav_query->findNearestPoly(a.pos, ext, &filter, &start_ref, nearest_pos);

		dtCrowdAgentParams ap;
		std::memset(&ap, 0, sizeof(ap));
		ap.radius = a.radius;
		ap.height = 1.8f;
		ap.maxAcceleration = a.max_accel;
		ap.maxSpeed = a.max_speed;
		ap.collisionQueryRange = ap.radius * 8.0f;
		ap.pathOptimizationRange = ap.radius * 24.0f;
		ap.updateFlags = DT_CROWD_ANTICIPATE_TURNS | DT_CROWD_OPTIMIZE_VIS | DT_CROWD_OPTIMIZE_TOPO | DT_CROWD_OBSTACLE_AVOIDANCE | DT_CROWD_SEPARATION;
		ap.obstacleAvoidanceType = 3;
		ap.separationWeight = 2.0f;

		a.crowd_id = impl->crowd->addAgent(nearest_pos, &ap);
		if (a.crowd_id >= 0) {
			dtPolyRef target_ref = 0;
			float nearest_target[3] = {a.target[0], a.target[1], a.target[2]};
			if (dtStatusSucceed(impl->nav_query->findNearestPoly(a.target, ext, &filter, &target_ref, nearest_target)) && target_ref != 0) {
				impl->crowd->requestMoveTarget(a.crowd_id, target_ref, nearest_target);
			}
		}
	}

	auto t1 = std::chrono::steady_clock::now();
	impl->last_build_ms = std::chrono::duration<float, std::milli>(t1 - t0).count();
	return true;
}

void SubwayRecastCrowd::set_agent_target(int agent_idx, const Vector3 &target) {
	if (agent_idx < 0 || agent_idx >= static_cast<int>(impl->agents.size())) {
		return;
	}
	auto &a = impl->agents[agent_idx];
	a.target[0] = std::clamp(target.x, subway::RecastCrowdImpl::BMIN_X + 0.6f, subway::RecastCrowdImpl::BMAX_X - 0.6f);
	a.target[1] = 0.0f;
	a.target[2] = std::clamp(target.z, subway::RecastCrowdImpl::BMIN_Z + 1.0f, subway::RecastCrowdImpl::BMAX_Z - 1.0f);

	if (impl->crowd && impl->nav_query && a.crowd_id >= 0) {
		const dtQueryFilter *filter = impl->crowd->getFilter(0);
		const float ext[3] = {4.0f, 3.0f, 6.0f};
		dtPolyRef ref = 0;
		float nearest[3] = {a.target[0], a.target[1], a.target[2]};
		if (dtStatusSucceed(impl->nav_query->findNearestPoly(a.target, ext, filter, &ref, nearest)) && ref != 0) {
			impl->crowd->requestMoveTarget(a.crowd_id, ref, nearest);
		}
	}
}

void SubwayRecastCrowd::set_agent_params(int agent_idx, float max_speed, float max_accel) {
	if (agent_idx < 0 || agent_idx >= static_cast<int>(impl->agents.size())) {
		return;
	}
	auto &a = impl->agents[agent_idx];
	a.max_speed = std::max(1.0f, max_speed);
	a.max_accel = std::max(2.0f, max_accel);
	if (impl->crowd && a.crowd_id >= 0) {
		const dtCrowdAgent *ca = impl->crowd->getAgent(a.crowd_id);
		if (ca && ca->active) {
			dtCrowdAgentParams params = ca->params;
			params.maxSpeed = a.max_speed;
			params.maxAcceleration = a.max_accel;
			impl->crowd->updateAgentParameters(a.crowd_id, &params);
		}
	}
}

void SubwayRecastCrowd::teleport_agent(int agent_idx, const Vector3 &pos) {
	if (agent_idx < 0 || agent_idx >= static_cast<int>(impl->agents.size())) {
		return;
	}
	auto &a = impl->agents[agent_idx];
	a.pos[0] = std::clamp(pos.x, subway::RecastCrowdImpl::BMIN_X + 0.6f, subway::RecastCrowdImpl::BMAX_X - 0.6f);
	a.pos[1] = 0.0f;
	a.pos[2] = std::clamp(pos.z, subway::RecastCrowdImpl::BMIN_Z + 1.0f, subway::RecastCrowdImpl::BMAX_Z - 1.0f);
	a.vel[0] = a.vel[1] = a.vel[2] = 0.0f;

	if (impl->crowd && impl->nav_query) {
		if (a.crowd_id >= 0) {
			impl->crowd->removeAgent(a.crowd_id);
			a.crowd_id = -1;
		}
		const dtQueryFilter *filter = impl->crowd->getFilter(0);
		const float ext[3] = {4.0f, 3.0f, 6.0f};
		dtPolyRef ref = 0;
		float nearest[3] = {a.pos[0], a.pos[1], a.pos[2]};
		impl->nav_query->findNearestPoly(a.pos, ext, filter, &ref, nearest);

		dtCrowdAgentParams ap;
		std::memset(&ap, 0, sizeof(ap));
		ap.radius = a.radius;
		ap.height = 1.8f;
		ap.maxAcceleration = a.max_accel;
		ap.maxSpeed = a.max_speed;
		ap.collisionQueryRange = ap.radius * 8.0f;
		ap.pathOptimizationRange = ap.radius * 24.0f;
		ap.updateFlags = DT_CROWD_ANTICIPATE_TURNS | DT_CROWD_OPTIMIZE_VIS | DT_CROWD_OPTIMIZE_TOPO | DT_CROWD_OBSTACLE_AVOIDANCE | DT_CROWD_SEPARATION;
		ap.obstacleAvoidanceType = 3;
		ap.separationWeight = 2.0f;
		a.crowd_id = impl->crowd->addAgent(nearest, &ap);
		set_agent_target(agent_idx, Vector3(a.target[0], a.target[1], a.target[2]));
	}
}

void SubwayRecastCrowd::step_crowd(float dt) {
	if (!impl->crowd || dt <= 0.0f) {
		return;
	}
	const float clamped_dt = std::min(dt, 0.05f);
	impl->crowd->update(clamped_dt, nullptr);

	for (auto &a : impl->agents) {
		if (a.crowd_id >= 0) {
			const dtCrowdAgent *ca = impl->crowd->getAgent(a.crowd_id);
			if (ca && ca->active) {
				a.pos[0] = ca->npos[0];
				a.pos[1] = ca->npos[1];
				a.pos[2] = ca->npos[2];
				a.vel[0] = ca->vel[0];
				a.vel[1] = ca->vel[1];
				a.vel[2] = ca->vel[2];
			}
		}
	}
}

Vector3 SubwayRecastCrowd::get_agent_position(int agent_idx) const {
	if (agent_idx < 0 || agent_idx >= static_cast<int>(impl->agents.size())) {
		return Vector3();
	}
	const auto &a = impl->agents[agent_idx];
	return Vector3(a.pos[0], a.pos[1], a.pos[2]);
}

Vector3 SubwayRecastCrowd::get_agent_velocity(int agent_idx) const {
	if (agent_idx < 0 || agent_idx >= static_cast<int>(impl->agents.size())) {
		return Vector3();
	}
	const auto &a = impl->agents[agent_idx];
	return Vector3(a.vel[0], a.vel[1], a.vel[2]);
}

int SubwayRecastCrowd::get_agent_count() const {
	return static_cast<int>(impl->agents.size());
}

int SubwayRecastCrowd::get_navmesh_poly_count() const {
	return impl->poly_count;
}

float SubwayRecastCrowd::get_last_build_ms() const {
	return impl->last_build_ms;
}

PackedVector3Array SubwayRecastCrowd::get_navmesh_debug_edges() const {
	PackedVector3Array out;
	out.resize(static_cast<int64_t>(impl->debug_edges.size()));
	for (size_t i = 0; i < impl->debug_edges.size(); ++i) {
		out[static_cast<int64_t>(i)] = impl->debug_edges[i];
	}
	return out;
}

PackedVector3Array SubwayRecastCrowd::get_agent_corridor_points(int agent_idx) const {
	PackedVector3Array out;
	if (!impl->crowd || agent_idx < 0 || agent_idx >= static_cast<int>(impl->agents.size())) {
		return out;
	}
	const auto &a = impl->agents[agent_idx];
	if (a.crowd_id < 0) {
		return out;
	}
	const dtCrowdAgent *ca = impl->crowd->getAgent(a.crowd_id);
	if (!ca || !ca->active) {
		return out;
	}

	out.push_back(Vector3(ca->npos[0], ca->npos[1] + 0.35f, ca->npos[2]));
	for (int i = 0; i < ca->ncorners; ++i) {
		out.push_back(Vector3(ca->cornerVerts[i * 3 + 0], ca->cornerVerts[i * 3 + 1] + 0.35f, ca->cornerVerts[i * 3 + 2]));
	}
	out.push_back(Vector3(a.target[0], 0.35f, a.target[2]));
	return out;
}

void SubwayRecastCrowd::_bind_methods() {
	ClassDB::bind_method(D_METHOD("rebuild_navmesh", "obstacle_boxes"), &SubwayRecastCrowd::rebuild_navmesh);
	ClassDB::bind_method(D_METHOD("set_agent_target", "agent_idx", "target"), &SubwayRecastCrowd::set_agent_target);
	ClassDB::bind_method(D_METHOD("set_agent_params", "agent_idx", "max_speed", "max_accel"), &SubwayRecastCrowd::set_agent_params);
	ClassDB::bind_method(D_METHOD("teleport_agent", "agent_idx", "pos"), &SubwayRecastCrowd::teleport_agent);
	ClassDB::bind_method(D_METHOD("step_crowd", "dt"), &SubwayRecastCrowd::step_crowd);
	ClassDB::bind_method(D_METHOD("get_agent_position", "agent_idx"), &SubwayRecastCrowd::get_agent_position);
	ClassDB::bind_method(D_METHOD("get_agent_velocity", "agent_idx"), &SubwayRecastCrowd::get_agent_velocity);
	ClassDB::bind_method(D_METHOD("get_agent_count"), &SubwayRecastCrowd::get_agent_count);
	ClassDB::bind_method(D_METHOD("get_navmesh_poly_count"), &SubwayRecastCrowd::get_navmesh_poly_count);
	ClassDB::bind_method(D_METHOD("get_last_build_ms"), &SubwayRecastCrowd::get_last_build_ms);
	ClassDB::bind_method(D_METHOD("get_navmesh_debug_edges"), &SubwayRecastCrowd::get_navmesh_debug_edges);
	ClassDB::bind_method(D_METHOD("get_agent_corridor_points", "agent_idx"), &SubwayRecastCrowd::get_agent_corridor_points);
}
