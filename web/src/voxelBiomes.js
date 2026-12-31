import * as THREE from 'three';
import { applyCurvedWorld } from './curvedWorld.js';

export const BIOME_DISTANCE = 320;
export const BIOMES = [
  { id: 'urban', name: 'URBAN GRAFFITI YARDS', short: 'URBAN', accent: '#38bdf8' },
  { id: 'canyon', name: 'TERRAIN3D CANYON PASS', short: 'CANYON', accent: '#f59e0b' },
  { id: 'voxel', name: 'CRYSTAL VOXEL TUNNELS', short: 'VOXEL', accent: '#22d3ee' },
];

// ============================================================
// Face-culled 3D Voxel Mesher (same 3D volumetric model as godot_voxel VoxelMesherCubes)
// ============================================================
const VOXEL_FACES = [
  { dir: [1, 0, 0], corners: [[1, 0, 1], [1, 0, 0], [1, 1, 0], [1, 1, 1]] },
  { dir: [-1, 0, 0], corners: [[0, 0, 0], [0, 0, 1], [0, 1, 1], [0, 1, 0]] },
  { dir: [0, 1, 0], corners: [[0, 1, 1], [1, 1, 1], [1, 1, 0], [0, 1, 0]] },
  { dir: [0, -1, 0], corners: [[0, 0, 0], [1, 0, 0], [1, 0, 1], [0, 0, 1]] },
  { dir: [0, 0, 1], corners: [[0, 0, 1], [1, 0, 1], [1, 1, 1], [0, 1, 1]] },
  { dir: [0, 0, -1], corners: [[1, 0, 0], [0, 0, 0], [0, 1, 0], [1, 1, 0]] },
];

export function buildVoxelGeometry(grid, sx, sy, sz, palette, scale = [0.34, 0.34, 0.34], offset = [0, 0, 0]) {
  const positions = [];
  const normals = [];
  const colors = [];
  const indices = [];

  const get = (x, y, z) => {
    if (x < 0 || y < 0 || z < 0 || x >= sx || y >= sy || z >= sz) return 0;
    return grid[x + y * sx + z * sx * sy];
  };

  let vIdx = 0;
  for (let z = 0; z < sz; z++) {
    for (let y = 0; y < sy; y++) {
      for (let x = 0; x < sx; x++) {
        const val = get(x, y, z);
        if (val === 0) continue;
        const col = palette[val] || palette[1];
        for (let f = 0; f < 6; f++) {
          const face = VOXEL_FACES[f];
          if (get(x + face.dir[0], y + face.dir[1], z + face.dir[2]) !== 0) continue;
          // Subtle directional shading for crisp blocky voxel depth
          const shade = face.dir[1] > 0 ? 1.12 : (face.dir[2] !== 0 ? 0.96 : 0.86);
          for (let c = 0; c < 4; c++) {
            const corner = face.corners[c];
            positions.push(
              (x + corner[0] + offset[0]) * scale[0],
              (y + corner[1] + offset[1]) * scale[1],
              (z + corner[2] + offset[2]) * scale[2]
            );
            normals.push(face.dir[0], face.dir[1], face.dir[2]);
            colors.push(
              Math.min(1, col[0] * shade),
              Math.min(1, col[1] * shade),
              Math.min(1, col[2] * shade)
            );
          }
          indices.push(vIdx, vIdx + 1, vIdx + 2, vIdx, vIdx + 2, vIdx + 3);
          vIdx += 4;
        }
      }
    }
  }

  const geo = new THREE.BufferGeometry();
  geo.setAttribute('position', new THREE.Float32BufferAttribute(positions, 3));
  geo.setAttribute('normal', new THREE.Float32BufferAttribute(normals, 3));
  geo.setAttribute('color', new THREE.Float32BufferAttribute(colors, 3));
  geo.setIndex(indices);
  return geo;
}

// ============================================================
// Destructible Cracked Voxel Barrier (9 x 7 x 3 live-carvable 3D voxel volume)
// ============================================================
const WALL_PALETTE = {
  1: [0.54, 0.31, 0.19], // terracotta brick
  2: [0.68, 0.40, 0.23], // sandstone block
  3: [1.0, 0.62, 0.14],  // glowing magma crack core
};

let sharedVoxelWallMat = null;
let sharedAoMat = null;

function getVoxelWallMaterial() {
  if (!sharedVoxelWallMat) {
    sharedVoxelWallMat = new THREE.MeshStandardMaterial({
      vertexColors: true,
      roughness: 0.62,
      metalness: 0.12,
      emissive: 0xff6a00,
      emissiveIntensity: 0.22,
    });
    applyCurvedWorld(sharedVoxelWallMat);
  }
  return sharedVoxelWallMat;
}

function getAoMaterial() {
  if (!sharedAoMat) {
    sharedAoMat = new THREE.MeshBasicMaterial({
      color: 0x000000,
      transparent: true,
      opacity: 0.46,
      depthWrite: false,
    });
    applyCurvedWorld(sharedAoMat);
  }
  return sharedAoMat;
}

export function createVoxelBarrierObstacle(laneIdx, centerZ, x) {
  const sx = 9, sy = 7, sz = 3;
  const grid = new Uint8Array(sx * sy * sz);
  for (let z = 0; z < sz; z++) {
    for (let y = 0; y < sy; y++) {
      for (let vx = 0; vx < sx; vx++) {
        const isCrack = (vx === 4 && y >= 1 && y <= 5) || (y === 3 && vx >= 2 && vx <= 6);
        grid[vx + y * sx + z * sx * sy] = isCrack ? 3 : ((vx + y + z) % 2 === 0 ? 1 : 2);
      }
    }
  }

  const group = new THREE.Group();
  group.position.set(x, 0, centerZ);

  const geo = buildVoxelGeometry(grid, sx, sy, sz, WALL_PALETTE, [0.29, 0.30, 0.28], [-sx * 0.5, 0, -sz * 0.5]);
  const mesh = new THREE.Mesh(geo, getVoxelWallMaterial());
  mesh.castShadow = true;
  mesh.receiveShadow = true;
  mesh.frustumCulled = false;
  group.add(mesh);

  // Subtle glowing sign strip across crack so players recognize smashable voxel walls at 50 m/s
  const aoGeo = new THREE.PlaneGeometry(2.7, 1.25);
  aoGeo.rotateX(-Math.PI * 0.5);
  const ao = new THREE.Mesh(aoGeo, getAoMaterial());
  ao.position.y = 0.03;
  group.add(ao);

  group.userData.dispose = () => {
    mesh.geometry?.dispose();
    aoGeo.dispose();
  };

  return {
    type: 'voxel_barrier',
    lane: laneIdx,
    x,
    z: centerZ,
    prevZ: centerZ,
    halfWidth: 1.28,
    halfLen: 0.48,
    height: 2.15,
    minY: 0,
    smashed: false,
    voxelGrid: grid,
    voxelDims: [sx, sy, sz],
    voxelMesh: mesh,
    mesh: group,
  };
}

/**
 * Carves a real 3D spherical blast tunnel right through the voxel wall's Uint8Array volume
 * and rebuilds the jagged outer voxel frame live!
 */
export function carveVoxelBarrier(obstacle, impactWorldX, impactWorldY) {
  if (!obstacle || obstacle.smashed) return false;
  obstacle.smashed = true;
  const [sx, sy, sz] = obstacle.voxelDims;
  const grid = obstacle.voxelGrid;

  const cx = THREE.MathUtils.clamp((impactWorldX - obstacle.x) / 0.29 + sx * 0.5, 2.0, sx - 2.0);
  const cy = THREE.MathUtils.clamp(impactWorldY / 0.30, 1.5, sy - 1.5);
  const cz = sz * 0.5;
  const r2 = 3.1 * 3.1;

  for (let z = 0; z < sz; z++) {
    for (let y = 0; y < sy; y++) {
      for (let vx = 0; vx < sx; vx++) {
        const dx = vx + 0.5 - cx;
        const dy = y + 0.5 - cy;
        const dz = z + 0.5 - cz;
        if (dx * dx + dy * dy + dz * dz <= r2) {
          grid[vx + y * sx + z * sx * sy] = 0;
        }
      }
    }
  }

  const rebuilt = buildVoxelGeometry(grid, sx, sy, sz, WALL_PALETTE, [0.29, 0.30, 0.28], [-sx * 0.5, 0, -sz * 0.5]);
  obstacle.voxelMesh.geometry?.dispose();
  obstacle.voxelMesh.geometry = rebuilt;
  if (rebuilt.attributes.position.count === 0) {
    obstacle.voxelMesh.visible = false;
  }
  return true;
}

// ============================================================
// Multi-Biome Scenic Controller (Terrain3D Canyon Pass + Voxel Crystal Tunnels)
// ============================================================
export class BiomeScenicController {
  constructor(scene) {
    this.scene = scene;
    this.currentBiomeIndex = 0;
    this.manualBiomeOffset = 0;
    this.canyonHeightSamples = 0;
    this.voxelTunnelBlocks = 0;

    this.canyonGroup = new THREE.Group();
    this.canyonSegments = [];
    this.voxelGroup = new THREE.Group();
    this.voxelSlices = [];

    this._buildTerrain3DCanyonPass();
    this._buildCrystalVoxelTunnels();

    this.canyonGroup.visible = false;
    this.voxelGroup.visible = false;
    this.scene.add(this.canyonGroup);
    this.scene.add(this.voxelGroup);
  }

  _buildTerrain3DCanyonPass() {
    // Sculpt 2 seamless looping 64x96 heightmap terrain strips matching our Godot Terrain3DData canyon heightmap
    const segLen = 96;
    const width = 92;
    const segX = 48;
    const segZ = 36;
    const geo = new THREE.PlaneGeometry(width, segLen, segX, segZ);
    geo.rotateX(-Math.PI * 0.5);

    const pos = geo.attributes.position;
    const colors = new Float32Array(pos.count * 3);
    const col = new THREE.Color();

    for (let i = 0; i < pos.count; i++) {
      const wx = pos.getX(i);
      const wz = pos.getZ(i);
      const absX = Math.abs(wx);
      let h = -0.8;
      if (absX < 7.2) {
        h = -0.85; // Clear recessed channel for the 3-lane subway tracks
        col.set('#6c584c');
      } else {
        const ridge = Math.min(1, (absX - 7.2) / 26.0);
        // Periodic along Z (segLen = 96) so chunks tile with ZERO seams!
        const zPhase = (wz / segLen) * Math.PI * 2;
        const strata = Math.sin(zPhase * 2 + wx * 0.09) * 3.8 + Math.cos(zPhase * 3 - wx * 0.06) * 2.1;
        h = ridge * ridge * 23.0 + ridge * (4.8 + strata);
        if (h > 15.5) col.set('#df8f4f');
        else if (h > 7.5) col.set('#b45a33');
        else col.set('#846a45');
      }
      pos.setY(i, h);
      colors[i * 3 + 0] = col.r;
      colors[i * 3 + 1] = col.g;
      colors[i * 3 + 2] = col.b;
    }
    geo.setAttribute('color', new THREE.BufferAttribute(colors, 3));
    geo.computeVertexNormals();
    this.canyonHeightSamples = pos.count * 3;

    const mat = new THREE.MeshStandardMaterial({
      vertexColors: true,
      roughness: 0.88,
      metalness: 0.03,
      flatShading: true,
    });
    applyCurvedWorld(mat);

    for (let i = 0; i < 3; i++) {
      const m = new THREE.Mesh(geo, mat);
      m.position.set(0, -0.3, 28 - i * segLen);
      m.receiveShadow = true;
      m.frustumCulled = false;
      this.canyonGroup.add(m);
      this.canyonSegments.push(m);
    }
  }

  _buildCrystalVoxelTunnels() {
    const sx = 22, sy = 12, sz = 8;
    const grid = new Uint8Array(sx * sy * sz);
    let solidCount = 0;
    for (let z = 0; z < sz; z++) {
      for (let y = 0; y < sy; y++) {
        for (let x = 0; x < sx; x++) {
          const dx = x - (sx - 1) * 0.5;
          const isWall = Math.abs(dx) >= 6.8;
          const isRoof = y >= 9 && (Math.abs(dx) + (11 - y) * 1.45 > 4.6);
          if (isWall || isRoof) {
            const isCrystal = (x * 7 + y * 13 + z * 5) % 11 === 0;
            grid[x + y * sx + z * sx * sy] = isCrystal ? 3 : ((x + y) % 2 === 0 ? 1 : 2);
            solidCount++;
          }
        }
      }
    }
    this.voxelTunnelBlocks = solidCount * 9;

    const tunnelPalette = {
      1: [0.16, 0.21, 0.30], // dark basalt voxel
      2: [0.24, 0.30, 0.42], // slate rock voxel
      3: [0.14, 0.88, 0.98], // glowing cyan crystal vein
    };
    const geo = buildVoxelGeometry(grid, sx, sy, sz, tunnelPalette, [1.05, 1.05, 3.0], [-sx * 0.5, 0, -sz * 0.5]);
    const mat = new THREE.MeshStandardMaterial({
      vertexColors: true,
      roughness: 0.58,
      metalness: 0.22,
      emissive: 0x0ea5e9,
      emissiveIntensity: 0.22,
    });
    applyCurvedWorld(mat);

    for (let i = 0; i < 9; i++) {
      const m = new THREE.Mesh(geo, mat);
      m.position.set(0, 0, 18 - i * 24);
      m.frustumCulled = false;
      this.voxelGroup.add(m);
      this.voxelSlices.push(m);
    }
  }

  get currentBiome() {
    return BIOMES[this.currentBiomeIndex];
  }

  cycleBiomeManual() {
    this.manualBiomeOffset = (this.manualBiomeOffset + 1) % BIOMES.length;
    this.setBiome((this.currentBiomeIndex + 1) % BIOMES.length);
    return this.currentBiome;
  }

  reset() {
    this.manualBiomeOffset = 0;
    this.setBiome(0);
  }

  setBiome(idx) {
    this.currentBiomeIndex = idx % BIOMES.length;
    this.canyonGroup.visible = this.currentBiomeIndex === 1;
    this.voxelGroup.visible = this.currentBiomeIndex === 2;
  }

  update(dt, speed, distance) {
    const targetIdx = (Math.floor(distance / BIOME_DISTANCE) + this.manualBiomeOffset) % BIOMES.length;
    let changedBiome = null;
    if (targetIdx !== this.currentBiomeIndex) {
      this.setBiome(targetIdx);
      changedBiome = this.currentBiome;
    }

    if (speed > 0) {
      const dz = speed * dt;
      if (this.canyonGroup.visible) {
        const total = 3 * 96;
        for (const seg of this.canyonSegments) {
          seg.position.z += dz;
          if (seg.position.z > 76) seg.position.z -= total;
        }
      }
      if (this.voxelGroup.visible) {
        const total = this.voxelSlices.length * 24;
        for (const sl of this.voxelSlices) {
          sl.position.z += dz;
          if (sl.position.z > 36) sl.position.z -= total;
        }
      }
    }
    return changedBiome;
  }
}
