# Subway Dash 3D — Godot 4.6 (5-Tool Native Rebuild)

A faithful, upgraded 3D endless runner rebuild of [subway-dash-3d](https://github.com/yamipubg12-debug/subway-dash-3d) powered by **Godot 4.6** and all **5 native C++ game-dev tools** working together in real time:

| # | Tool | Role in Subway Dash 3D |
|---|------|------------------------|
| 1 | **[JoltPhysics](https://github.com/jrouwe/JoltPhysics)** | Godot 4.6 Jolt 3D physics backend + native C++ `SubwayJoltSim` (`libJolt.a`) simulating tumbling rigid-body voxel debris chunks bouncing off floors and subway trains |
| 2 | **[Terrain3D](https://github.com/TokisanGames/Terrain3D)** | Sculpted Canyon/Coastal Pass biome (`Terrain3D` + `Terrain3DData` + Android-safe `max_regions = 128`) seamlessly cycling with the corridor |
| 3 | **[godot_voxel](https://github.com/Zylann/godot_voxel)** | Underground Crystal Voxel Tunnels (`VoxelTerrain` + `VoxelMesherCubes`) AND **destructible cracked voxel barriers** carved live via `VoxelTool.do_sphere()` when smashed |
| 4 | **[Effekseer](https://github.com/effekseer/Effekseer)** | Native C++ `SubwayEffekseerVFX` (`libEffekseer.a`) loading real `.efkefc` particle effects + custom Sprite/Ring/Ribbon collectors batched into Godot Forward+/Mobile `MultiMeshInstance3D` |
| 5 | **[Recast Navigation](https://github.com/recastnavigation/recastnavigation)** | Native C++ `SubwayRecastCrowd` (`Recast` + `Detour` + `DetourCrowd`) rebuilding a dynamic corridor navmesh around trains & barriers and steering the Inspector Guard, Bulldog, and Patrol Drones |

## Features
- **3 Seamless Biomes** (with synchronized global curved-world vertex bending): Urban Graffiti Yards -> Terrain3D Canyon Pass -> Crystal Voxel Tunnels
- **Destructible Voxel Mechanic**: Roll, ride a Hoverboard, or use Super Sneakers through cracked voxel walls to carve real voxel holes, launch JoltPhysics debris, burst Effekseer sparks, and earn **+15 bonus coins**
- **Full Subway Dash 3D Parity**: 5 unlockable runners (`Jake`, `Tricky`, `Fresh`, `Yutani`, `King` with rigged `.glb` models + procedural rigs), 4 hoverboards with perks, 4 upgradeable power-ups (Jetpack, Coin Magnet, Super Sneakers, 2x Multiplier), 75s Day / Sunset / Night cycle, procedural synthesized music & SFX, persistent save
- **Live F3 / Touch Tech Overlay**: Toggle anytime (press `F3` or tap `F3` on mobile) to see live Recast navmesh wireframes, DetourCrowd steering paths, and real-time counters for all 5 tools
- **Mobile & Desktop Ready**: Touch swipe + double-tap hoverboard + on-screen HUD buttons for Android, plus Keyboard (`WASD`/Arrows, `Space`, `Shift`/`E`, `P`/`Esc`, `T`, `M`, `F3`), Mouse-drag swipe, and Gamepad

## Play Instantly in Your Browser (Phone & Desktop)
**[Play Subway Dash 3D (5-Tool WASM Edition)](https://yamipubg12-debug.github.io/subway-dash-3d-godot/)** — runs directly in **Android Chrome**, **iPhone Safari**, and Desktop browsers with zero install!
- Powered by real C++ **JoltPhysics 5.7**, **Effekseer 1.8**, and **Recast/DetourCrowd 1.6** compiled to single-threaded WebAssembly (`web/public/wasm/subway_core.wasm`), plus procedural **Terrain3D Canyon Pass** & **Voxel Crystal Tunnels** + live carvable voxel barriers.
- Tap **BIOME** (`B`) to switch between Urban / Canyon / Voxel anytime, and tap **F3** (`F3`) to inspect live 3D Recast NavMesh wireframes and real-time counters for all 5 engines.

## Download & Play (Android APK / Windows PC / Godot 4.6)
Check the **[Releases](../../releases/latest)** page (built automatically by GitHub Actions):
- **Android Phone**: Download `SubwayDash3D-Android-arm64.apk` and install directly on Android (arm64-v8a).
- **Windows PC**: Download `SubwayDash3D-Windows-x86_64.zip`, extract, and run `SubwayDash3D-Windows-x86_64.exe`.
- **Godot 4.6 Editor**: Download `SubwayDash3D-Godot46-Project.zip` and open `project/project.godot` in Godot 4.6+.

## Building Locally (Linux)
```bash
# Build native C++ subway_core GDExtension (links JoltPhysics, Effekseer, Recast, godot-cpp)
cmake -S native -B native/build_release -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_PREFIX_PATH=$HOME/.local \
  -DGODOT_CPP_DIR=/path/to/godot-cpp \
  -DSUBWAY_TARGET_PLATFORM=linux -DSUBWAY_TARGET_BUILD=release -DSUBWAY_TARGET_ARCH=x86_64
cmake --build native/build_release -j$(nproc)

# Run automated headless 5-tool verification in Godot 4.6
godot --headless --path project --import
godot --headless --path project --script res://tests/verify_all_tools.gd
```
