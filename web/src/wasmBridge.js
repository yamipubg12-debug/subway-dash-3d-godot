import * as THREE from 'three';
import { applyCurvedWorld } from './curvedWorld.js';
import { LANES } from './config.js';

const MAX_DEBRIS = 140;
const MAX_VFX = 1600;
const MAX_OBS_BOXES = 32;

/**
 * Connects Three.js to the real C++ WebAssembly engine (subway_core.wasm)
 * containing JoltPhysics 5.7, Effekseer 1.8, and Recast/DetourCrowd 1.6.
 */
export class SubwayWasmBridge {
  constructor(scene) {
    this.scene = scene;
    this.mod = null;
    this.ready = false;
    this.debugEnabled = false;

    this._obsPtr = 0;
    this._navRebuildTimer = 0;
    this._joltSyncTimer = 0;
    this._dronePhase = 0;
    this._jetpackHandle = -1;
    this._boardHandle = -1;

    // Pre-allocated scratch objects (zero per-frame allocations)
    this._mat4 = new THREE.Matrix4();
    this._pos = new THREE.Vector3();
    this._quat = new THREE.Quaternion();
    this._scale = new THREE.Vector3();
    this._color = new THREE.Color();
    this._camDir = new THREE.Vector3();

    this._setupInstancedRenderers();
    this._setupPatrolDrones();
    this._setupDebugLines();
  }

  async init() {
    try {
      const wasmUrl = new URL('./wasm/subway_core.js', document.baseURI).href;
      const factoryMod = await import(/* @vite-ignore */ wasmUrl);
      const createSubwayCoreWasm = factoryMod.default || factoryMod.createSubwayCoreWasm;
      this.mod = await createSubwayCoreWasm({
        locateFile: (p) => new URL(`./wasm/${p}`, document.baseURI).href,
      });

      const ok = this.mod._sc_init();
      this.ready = ok === 1;
      this._obsPtr = this.mod._malloc(MAX_OBS_BOXES * 6 * 4);

      if (this.ready) {
        await this._loadEffekseerFiles();
        this.mod._sc_recast_rebuild(0, 0);
      }
      return this.ready;
    } catch (err) {
      console.warn('SubwayWasmBridge init warning:', err);
      this.ready = false;
      return false;
    }
  }

  async _loadEffekseerFiles() {
    const files = {
      laser: './effects/Laser01.efkefc',
      burst_gold: './effects/square_g.efkefc',
      burst_cyan: './effects/square_b.efkefc',
      burst_red: './effects/square_r.efkefc',
      spark: './effects/CullingSprite.efkefc',
    };
    for (const [key, url] of Object.entries(files)) {
      try {
        const res = await fetch(new URL(url, document.baseURI).href);
        if (!res.ok) continue;
        const buf = new Uint8Array(await res.arrayBuffer());
        const dataPtr = this.mod._malloc(buf.length);
        this.mod.HEAPU8.set(buf, dataPtr);

        const nameLen = this.mod.lengthBytesUTF8(key) + 1;
        const namePtr = this.mod._malloc(nameLen);
        this.mod.stringToUTF8(key, namePtr, nameLen);

        this.mod._sc_efk_load_effect(namePtr, dataPtr, buf.length);

        this.mod._free(namePtr);
        this.mod._free(dataPtr);
      } catch {
        // Non-fatal if single effect fetch fails
      }
    }
  }

  _playEfk(name, x, y, z, scale, hexColor, scrollWorld = true) {
    if (!this.ready) return -1;
    this._color.setHex(hexColor);
    const nameLen = this.mod.lengthBytesUTF8(name) + 1;
    const namePtr = this.mod._malloc(nameLen);
    this.mod.stringToUTF8(name, namePtr, nameLen);
    const handle = this.mod._sc_efk_play(
      namePtr, x, y, z, scale,
      this._color.r, this._color.g, this._color.b, 1.0,
      scrollWorld ? 1 : 0
    );
    this.mod._free(namePtr);
    return handle;
  }

  _setupInstancedRenderers() {
    // 1. JoltPhysics tumbling rigid-body debris cubes
    const debrisGeo = new THREE.BoxGeometry(1, 1, 1);
    const debrisMat = new THREE.MeshStandardMaterial({
      color: 0xffffff,
      roughness: 0.55,
      metalness: 0.14,
      emissive: 0xff7b22,
      emissiveIntensity: 0.18,
    });
    applyCurvedWorld(debrisMat);
    this.debrisMesh = new THREE.InstancedMesh(debrisGeo, debrisMat, MAX_DEBRIS);
    this.debrisMesh.count = 0;
    this.debrisMesh.frustumCulled = false;
    this.debrisMesh.castShadow = false;
    this.scene.add(this.debrisMesh);

    // 2. Effekseer simulated particles + bursts (additive glowing sprites)
    const vfxGeo = new THREE.IcosahedronGeometry(0.5, 0);
    const vfxMat = new THREE.MeshBasicMaterial({
      color: 0xffffff,
      transparent: true,
      opacity: 0.92,
      blending: THREE.AdditiveBlending,
      depthWrite: false,
    });
    applyCurvedWorld(vfxMat);
    this.vfxMesh = new THREE.InstancedMesh(vfxGeo, vfxMat, MAX_VFX);
    this.vfxMesh.count = 0;
    this.vfxMesh.frustumCulled = false;
    this.scene.add(this.vfxMesh);
  }

  _setupPatrolDrones() {
    this.drones = [];
    const hullGeo = new THREE.SphereGeometry(0.42, 10, 8);
    const ringGeo = new THREE.TorusGeometry(0.52, 0.08, 8, 16);
    const hullMat = new THREE.MeshStandardMaterial({ color: 0x1e293b, roughness: 0.3, metalness: 0.78 });
    const cyanMat = new THREE.MeshBasicMaterial({ color: 0x38bdf8 });
    const redMat = new THREE.MeshBasicMaterial({ color: 0xef4444 });
    applyCurvedWorld(hullMat);
    applyCurvedWorld(cyanMat);
    applyCurvedWorld(redMat);

    for (let i = 0; i < 3; i++) {
      const group = new THREE.Group();
      const hull = new THREE.Mesh(hullGeo, hullMat);
      hull.position.y = 2.65;
      group.add(hull);
      const ring = new THREE.Mesh(ringGeo, i === 1 ? redMat : cyanMat);
      ring.position.y = 2.65;
      ring.rotation.x = Math.PI * 0.5;
      group.add(ring);
      group.position.set(LANES[i], 0, -14 - i * 9);
      group.visible = false;
      this.scene.add(group);
      this.drones.push(group);
    }
  }

  _setupDebugLines() {
    // Live Recast NavMesh wireframe (cyan)
    this._navMaxVerts = 2048;
    const navGeo = new THREE.BufferGeometry();
    this._navPosAttr = new THREE.BufferAttribute(new Float32Array(this._navMaxVerts * 3), 3);
    navGeo.setAttribute('position', this._navPosAttr);
    navGeo.setDrawRange(0, 0);
    const navMat = new THREE.LineBasicMaterial({ color: 0x22d3ee, transparent: true, opacity: 0.85 });
    applyCurvedWorld(navMat);
    this.navLines = new THREE.LineSegments(navGeo, navMat);
    this.navLines.frustumCulled = false;
    this.navLines.visible = false;
    this.scene.add(this.navLines);

    // Live DetourCrowd agent steering paths (bright lime green)
    this._pathMaxVerts = 512;
    const pathGeo = new THREE.BufferGeometry();
    this._pathPosAttr = new THREE.BufferAttribute(new Float32Array(this._pathMaxVerts * 3), 3);
    pathGeo.setAttribute('position', this._pathPosAttr);
    pathGeo.setDrawRange(0, 0);
    const pathMat = new THREE.LineBasicMaterial({ color: 0x4ade80, transparent: true, opacity: 0.95 });
    applyCurvedWorld(pathMat);
    this.pathLines = new THREE.LineSegments(pathGeo, pathMat);
    this.pathLines.frustumCulled = false;
    this.pathLines.visible = false;
    this.scene.add(this.pathLines);
  }

  setDebugEnabled(on) {
    this.debugEnabled = Boolean(on);
    this.navLines.visible = this.debugEnabled;
    this.pathLines.visible = this.debugEnabled;
  }

  toggleDebug() {
    this.setDebugEnabled(!this.debugEnabled);
    return this.debugEnabled;
  }

  clearAll() {
    if (this.ready) {
      this.mod._sc_jolt_clear();
      this.mod._sc_efk_clear();
      this.mod._sc_recast_teleport(0, -1.45, 0, 4.2);
      this.mod._sc_recast_teleport(1, 1.45, 0, 4.5);
      for (let i = 0; i < 3; i++) {
        this.mod._sc_recast_teleport(2 + i, LANES[i], 0, -14 - i * 9);
      }
      this.mod._sc_recast_rebuild(0, 0);
    }
    this._jetpackHandle = -1;
    this._boardHandle = -1;
    this.debrisMesh.count = 0;
    this.vfxMesh.count = 0;
  }

  spawnVoxelSmash(pos, hexColor, speed) {
    if (!this.ready) return;
    this._color.setHex(hexColor);
    this.mod._sc_jolt_spawn_debris(
      pos.x, pos.y, pos.z, 22,
      this._color.r, this._color.g, this._color.b,
      0, 3.8, -speed * 0.22
    );
    this._playEfk('burst_cyan', pos.x, pos.y, pos.z, 0.48, 0x38f9ff, true);
    this._color.setHex(0xffb703);
    this.mod._sc_efk_spawn_burst(pos.x, pos.y, pos.z, this._color.r, this._color.g, this._color.b, 24, 11.0, 1);
    this._color.setHex(0x22d3ee);
    this.mod._sc_efk_spawn_shockwave(pos.x, pos.y, pos.z, this._color.r, this._color.g, this._color.b, 3.2);
  }

  spawnCoinPickup(pos) {
    if (!this.ready) return;
    this._playEfk('spark', pos.x, pos.y, pos.z, 0.22, 0xffd43b, true);
    this._color.setHex(0xffd43b);
    this.mod._sc_efk_spawn_burst(pos.x, pos.y, pos.z, this._color.r, this._color.g, this._color.b, 6, 5.2, 1);
  }

  spawnPowerupPickup(pos, hexColor = 0x38bdf8) {
    if (!this.ready) return;
    this._playEfk('burst_gold', pos.x, pos.y, pos.z, 0.36, hexColor, true);
    this._color.setHex(hexColor);
    this.mod._sc_efk_spawn_burst(pos.x, pos.y, pos.z, this._color.r, this._color.g, this._color.b, 14, 8.2, 1);
    this.mod._sc_efk_spawn_shockwave(pos.x, pos.y, pos.z, this._color.r, this._color.g, this._color.b, 2.4);
  }

  spawnHoverboardShockwave(pos, hexColor = 0x38bdf8) {
    if (!this.ready) return;
    this._color.setHex(hexColor);
    this.mod._sc_jolt_spawn_debris(pos.x, pos.y + 0.6, pos.z, 10, this._color.r, this._color.g, this._color.b, 0, 2.5, 2.0);
    this._playEfk('laser', pos.x, pos.y + 0.6, pos.z, 0.34, hexColor, false);
    this.mod._sc_efk_spawn_shockwave(pos.x, pos.y, pos.z, this._color.r, this._color.g, this._color.b, 3.6);
  }

  spawnCrashBurst(pos) {
    if (!this.ready) return;
    this._color.setHex(0xef4444);
    this.mod._sc_jolt_spawn_debris(pos.x, pos.y + 1.0, pos.z, 14, this._color.r, this._color.g, this._color.b, 0, 3.0, 2.0);
    this._playEfk('burst_red', pos.x, pos.y + 1.0, pos.z, 0.44, 0xff4f38, false);
    this.mod._sc_efk_spawn_burst(pos.x, pos.y + 1.0, pos.z, 1.0, 0.3, 0.2, 18, 9.5, 0);
  }

  updateRunnerTrails(pos, isJetpack, hasHoverboard, boardHex = 0x38bdf8) {
    if (!this.ready) return;
    if (isJetpack) {
      const fx = pos.x, fy = pos.y + 0.65, fz = pos.z + 0.55;
      if (this._jetpackHandle < 0) {
        this._jetpackHandle = this._playEfk('burst_red', fx, fy, fz, 0.25, 0xff8800, false);
      } else {
        this.mod._sc_efk_set_pos(this._jetpackHandle, fx, fy, fz);
      }
      this.mod._sc_efk_spawn_burst(fx, fy, fz, 1.0, Math.random() > 0.4 ? 0.6 : 0.92, 0.12, 2, 3.2, 1);
    } else if (this._jetpackHandle >= 0) {
      this.mod._sc_efk_stop(this._jetpackHandle);
      this._jetpackHandle = -1;
    }

    if (hasHoverboard && !isJetpack) {
      const bx = pos.x, by = pos.y + 0.16, bz = pos.z + 0.45;
      if (Math.random() < 0.45) {
        this._color.setHex(boardHex);
        this.mod._sc_efk_spawn_burst(bx, by, bz, this._color.r, this._color.g, this._color.b, 1, 2.2, 1);
      }
      if (this._boardHandle < 0) {
        this._boardHandle = this._playEfk('burst_cyan', bx, by, bz, 0.18, boardHex, false);
      } else {
        this.mod._sc_efk_set_pos(this._boardHandle, bx, by, bz);
      }
    } else if (this._boardHandle >= 0) {
      this.mod._sc_efk_stop(this._boardHandle);
      this._boardHandle = -1;
    }
  }

  _packObstacles(obstacles) {
    let count = 0;
    const base = this._obsPtr >> 2;
    const heap = this.mod.HEAPF32;
    for (let i = 0; i < obstacles.length && count < MAX_OBS_BOXES; i++) {
      const o = obstacles[i];
      if (o.smashed) continue;
      if (o.z < -45 || o.z > 20) continue;
      const off = base + count * 6;
      const h = o.height || 2.0;
      heap[off + 0] = o.x;
      heap[off + 1] = h * 0.5;
      heap[off + 2] = o.z;
      heap[off + 3] = o.halfWidth || 1.2;
      heap[off + 4] = h * 0.5;
      heap[off + 5] = o.halfLen || 0.5;
      count++;
    }
    return count;
  }

  step(dt, scrollSpeed, camera, obstacles, playerX, chaserDist, isPlaying) {
    if (!this.ready) return null;
    this._dronePhase += dt;

    // 1. Sync obstacle boxes into JoltPhysics & Recast NavMesh
    this._joltSyncTimer -= dt;
    this._navRebuildTimer -= dt;
    let obsCount = -1;
    if (this._joltSyncTimer <= 0) {
      this._joltSyncTimer = 0.14;
      obsCount = this._packObstacles(obstacles);
      this.mod._sc_jolt_sync_obstacles(this._obsPtr, obsCount);
    }
    if (this._navRebuildTimer <= 0) {
      this._navRebuildTimer = 0.16;
      if (obsCount < 0) obsCount = this._packObstacles(obstacles);
      this.mod._sc_recast_rebuild(this._obsPtr, obsCount);
    }

    // 2. Step JoltPhysics rigid-body debris
    this.mod._sc_jolt_step(dt, scrollSpeed);
    const dCount = Math.min(MAX_DEBRIS, this.mod._sc_jolt_debris_count());
    this.debrisMesh.count = dCount;
    if (dCount > 0) {
      const ptr = this.mod._sc_jolt_debris_ptr() >> 2;
      const heap = this.mod.HEAPF32;
      for (let i = 0; i < dCount; i++) {
        const off = ptr + i * 19;
        const e = this._mat4.elements;
        for (let k = 0; k < 16; k++) e[k] = heap[off + k];
        this.debrisMesh.setMatrixAt(i, this._mat4);
        this._color.setRGB(heap[off + 16], heap[off + 17], heap[off + 18]);
        this.debrisMesh.setColorAt(i, this._color);
      }
      this.debrisMesh.instanceMatrix.needsUpdate = true;
      if (this.debrisMesh.instanceColor) this.debrisMesh.instanceColor.needsUpdate = true;
    }

    // 3. Step Effekseer particle engine & upload live particles
    camera.getWorldDirection(this._camDir);
    this.mod._sc_efk_step(
      dt, scrollSpeed,
      camera.position.x, camera.position.y, camera.position.z,
      this._camDir.x, this._camDir.y, this._camDir.z
    );
    const vCount = Math.min(MAX_VFX, this.mod._sc_efk_particle_count());
    this.vfxMesh.count = vCount;
    if (vCount > 0) {
      const vptr = this.mod._sc_efk_particles_ptr() >> 2;
      const heap = this.mod.HEAPF32;
      for (let i = 0; i < vCount; i++) {
        const off = vptr + i * 8;
        const s = heap[off + 3];
        this._pos.set(heap[off + 0], heap[off + 1], heap[off + 2]);
        this._scale.set(s, s, s);
        this._mat4.compose(this._pos, this._quat, this._scale);
        this.vfxMesh.setMatrixAt(i, this._mat4);
        const a = heap[off + 7];
        this._color.setRGB(heap[off + 4] * a, heap[off + 5] * a, heap[off + 6] * a);
        this.vfxMesh.setColorAt(i, this._color);
      }
      this.vfxMesh.instanceMatrix.needsUpdate = true;
      if (this.vfxMesh.instanceColor) this.vfxMesh.instanceColor.needsUpdate = true;
    }

    // 4. Update Recast/DetourCrowd targets (Guard, Bulldog, 3 Patrol Drones)
    let flankL = THREE.MathUtils.clamp(playerX - 1.45, -4.7, 4.7);
    let flankR = THREE.MathUtils.clamp(playerX + 1.45, -4.7, 4.7);
    if (playerX < -2.0) { flankL = playerX + 1.15; flankR = playerX + 2.35; }
    else if (playerX > 2.0) { flankR = playerX - 1.15; flankL = playerX - 2.35; }

    this.mod._sc_recast_set_target(0, flankL, 0, chaserDist);
    this.mod._sc_recast_set_target(1, flankR, 0, chaserDist + 0.35);
    for (let i = 0; i < 3; i++) {
      const tx = Math.sin(this._dronePhase * (0.65 + i * 0.22) + i * 2.1) * 3.4;
      const tz = -12 - i * 10.5 + Math.cos(this._dronePhase * 0.8 + i) * 4.5;
      this.mod._sc_recast_set_target(2 + i, tx, 0, tz);
    }
    this.mod._sc_recast_step(dt);

    // Sync Patrol Drone visual meshes from DetourCrowd
    for (let i = 0; i < 3; i++) {
      const dn = this.drones[i];
      dn.visible = isPlaying;
      const ax = this.mod._sc_recast_agent_x(2 + i);
      const az = this.mod._sc_recast_agent_z(2 + i);
      const vx = this.mod._sc_recast_agent_vx(2 + i);
      dn.position.x = THREE.MathUtils.lerp(dn.position.x, ax, 1 - Math.exp(-9 * dt));
      dn.position.y = Math.sin(this._dronePhase * 3.5 + i) * 0.28;
      dn.position.z = THREE.MathUtils.lerp(dn.position.z, az, 1 - Math.exp(-9 * dt));
      dn.rotation.z = THREE.MathUtils.clamp(-vx * 0.06, -0.35, 0.35);
      dn.rotation.y += dt * 1.8;
    }

    // 5. Update F3 3D Recast NavMesh + DetourCrowd debug wireframes when enabled
    if (this.debugEnabled) {
      this._syncDebugLines();
    }

    return {
      guardX: this.mod._sc_recast_agent_x(0),
      guardZ: this.mod._sc_recast_agent_z(0),
      dogX: this.mod._sc_recast_agent_x(1),
      dogZ: this.mod._sc_recast_agent_z(1),
    };
  }

  _syncDebugLines() {
    const heap = this.mod.HEAPF32;

    const navFloats = Math.min(this._navMaxVerts * 3, this.mod._sc_recast_debug_edge_floats());
    if (navFloats > 0) {
      const ptr = this.mod._sc_recast_debug_edges_ptr() >> 2;
      this._navPosAttr.array.set(heap.subarray(ptr, ptr + navFloats));
      this._navPosAttr.needsUpdate = true;
    }
    this.navLines.geometry.setDrawRange(0, Math.floor(navFloats / 3));

    const pathFloats = Math.min(this._pathMaxVerts * 3, this.mod._sc_recast_path_edge_floats());
    if (pathFloats > 0) {
      const ptr = this.mod._sc_recast_path_edges_ptr() >> 2;
      this._pathPosAttr.array.set(heap.subarray(ptr, ptr + pathFloats));
      this._pathPosAttr.needsUpdate = true;
    }
    this.pathLines.geometry.setDrawRange(0, Math.floor(pathFloats / 3));
  }

  getStats() {
    if (!this.ready) {
      return {
        wasmReady: false,
        joltDebris: 0, joltBodies: 0, joltMs: 0,
        efkLoaded: 0, efkInstances: 0, efkRendered: 0, vfxTotal: 0,
        recastPolys: 0, recastAgents: 0, recastMs: 0,
      };
    }
    return {
      wasmReady: true,
      joltDebris: this.mod._sc_jolt_debris_count(),
      joltBodies: this.mod._sc_jolt_total_bodies(),
      joltMs: this.mod._sc_jolt_last_ms(),
      efkLoaded: this.mod._sc_efk_loaded_count(),
      efkInstances: this.mod._sc_efk_instance_count(),
      efkRendered: this.mod._sc_efk_rendered_count(),
      vfxTotal: this.mod._sc_efk_particle_count(),
      recastPolys: this.mod._sc_recast_poly_count(),
      recastAgents: 5,
      recastMs: this.mod._sc_recast_last_ms(),
    };
  }
}
