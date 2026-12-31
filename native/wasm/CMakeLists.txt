cmake_minimum_required(VERSION 3.20)
project(subway_core_wasm LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

if(DEFINED WASM_STAGE AND NOT "${WASM_STAGE}" STREQUAL "")
    list(PREPEND CMAKE_PREFIX_PATH "${WASM_STAGE}")
    list(PREPEND CMAKE_FIND_ROOT_PATH "${WASM_STAGE}")
endif()

find_package(Jolt REQUIRED)
find_package(recastnavigation REQUIRED)
find_path(EFFEKSEER_INCLUDE_DIR Effekseer.h HINTS ${CMAKE_PREFIX_PATH} PATH_SUFFIXES include include/Effekseer)
find_library(EFFEKSEER_LIBRARY NAMES Effekseer libEffekseer HINTS ${CMAKE_PREFIX_PATH} PATH_SUFFIXES lib)

add_executable(subway_core_wasm subway_wasm_bridge.cpp)

target_include_directories(subway_core_wasm PRIVATE "${EFFEKSEER_INCLUDE_DIR}")
target_link_libraries(subway_core_wasm PRIVATE
    Jolt::Jolt
    "${EFFEKSEER_LIBRARY}"
    RecastNavigation::Recast
    RecastNavigation::Detour
    RecastNavigation::DetourCrowd
    RecastNavigation::DetourTileCache
)

set_target_properties(subway_core_wasm PROPERTIES
    OUTPUT_NAME "subway_core"
    SUFFIX ".js"
)

target_link_options(subway_core_wasm PRIVATE
    -sMODULARIZE=1
    -sEXPORT_ES6=1
    -sEXPORT_NAME=createSubwayCoreWasm
    -sALLOW_MEMORY_GROWTH=1
    -sINITIAL_MEMORY=33554432
    -sSTACK_SIZE=2097152
    -sENVIRONMENT=web
    "-sEXPORTED_FUNCTIONS=['_malloc','_free','_sc_init','_sc_jolt_spawn_debris','_sc_jolt_sync_obstacles','_sc_jolt_step','_sc_jolt_clear','_sc_jolt_debris_count','_sc_jolt_total_bodies','_sc_jolt_last_ms','_sc_jolt_debris_ptr','_sc_efk_load_effect','_sc_efk_play','_sc_efk_set_pos','_sc_efk_stop','_sc_efk_spawn_burst','_sc_efk_spawn_shockwave','_sc_efk_step','_sc_efk_clear','_sc_efk_loaded_count','_sc_efk_instance_count','_sc_efk_rendered_count','_sc_efk_particle_count','_sc_efk_particles_ptr','_sc_recast_rebuild','_sc_recast_set_target','_sc_recast_teleport','_sc_recast_step','_sc_recast_agent_x','_sc_recast_agent_z','_sc_recast_agent_vx','_sc_recast_poly_count','_sc_recast_last_ms','_sc_recast_debug_edge_floats','_sc_recast_debug_edges_ptr','_sc_recast_path_edge_floats','_sc_recast_path_edges_ptr']"
    "-sEXPORTED_RUNTIME_METHODS=['HEAPF32','HEAPU8','stringToUTF8','lengthBytesUTF8']"
    -O3
)
