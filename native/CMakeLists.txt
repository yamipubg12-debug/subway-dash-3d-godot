cmake_minimum_required(VERSION 3.20)
if(POLICY CMP0091)
    cmake_policy(SET CMP0091 NEW)
endif()

project(subway_core LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

if(MSVC)
    set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded" CACHE STRING "" FORCE)
endif()

# Ensure Android NDK toolchain finds staged libraries inside CMAKE_PREFIX_PATH
if(ANDROID AND CMAKE_PREFIX_PATH)
    list(APPEND CMAKE_FIND_ROOT_PATH ${CMAKE_PREFIX_PATH})
endif()

# Options for either prebuilt godot-cpp (fast local build) or source add_subdirectory (CI cross-platform)
set(GODOT_CPP_DIR "" CACHE PATH "Path to godot-cpp repository")
set(GODOT_CPP_PREBUILT_LIB "" CACHE FILEPATH "Optional prebuilt libgodot-cpp static library")
set(SUBWAY_TARGET_PLATFORM "linux" CACHE STRING "Platform tag: linux, windows, android")
set(SUBWAY_TARGET_BUILD "release" CACHE STRING "Build tag: debug or release")
set(SUBWAY_TARGET_ARCH "x86_64" CACHE STRING "Arch tag: x86_64 or arm64")
set(SUBWAY_OUTPUT_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../project/addons/subway_core/bin" CACHE PATH "Output bin directory")

find_package(Threads REQUIRED)
find_package(Jolt REQUIRED)
find_package(recastnavigation REQUIRED)

# Locate Effekseer (installed via Effekseer CMake install)
find_path(EFFEKSEER_INCLUDE_DIR Effekseer.h HINTS ${CMAKE_PREFIX_PATH} PATH_SUFFIXES include)
find_library(EFFEKSEER_LIBRARY NAMES Effekseer libEffekseer HINTS ${CMAKE_PREFIX_PATH} PATH_SUFFIXES lib lib64)
if(NOT EFFEKSEER_INCLUDE_DIR OR NOT EFFEKSEER_LIBRARY)
    message(FATAL_ERROR "Could not locate Effekseer headers/library in CMAKE_PREFIX_PATH (${CMAKE_PREFIX_PATH})")
endif()

set(SUBWAY_SOURCES
    src/register_types.cpp
    src/subway_jolt_sim.cpp
    src/subway_effekseer_vfx.cpp
    src/subway_recast_crowd.cpp
)

add_library(subway_core SHARED ${SUBWAY_SOURCES})

if(GODOT_CPP_PREBUILT_LIB AND EXISTS "${GODOT_CPP_PREBUILT_LIB}")
    message(STATUS "Using prebuilt godot-cpp library: ${GODOT_CPP_PREBUILT_LIB}")
    target_include_directories(subway_core PRIVATE
        "${GODOT_CPP_DIR}/include"
        "${GODOT_CPP_DIR}/gen/include"
        "${GODOT_CPP_DIR}/gdextension"
    )
    if(SUBWAY_TARGET_BUILD STREQUAL "debug")
        target_compile_definitions(subway_core PRIVATE DEBUG_ENABLED DEBUG_METHODS_ENABLED)
    endif()
    target_link_libraries(subway_core PRIVATE "${GODOT_CPP_PREBUILT_LIB}")
elseif(GODOT_CPP_DIR AND EXISTS "${GODOT_CPP_DIR}/CMakeLists.txt")
    message(STATUS "Building godot-cpp from source: ${GODOT_CPP_DIR}")
    set(GODOTCPP_API_VERSION "4.6" CACHE STRING "" FORCE)
    set(GODOTCPP_TARGET "template_${SUBWAY_TARGET_BUILD}" CACHE STRING "" FORCE)
    set(GODOTCPP_USE_STATIC_CPP ON CACHE BOOL "" FORCE)
    add_subdirectory("${GODOT_CPP_DIR}" "${CMAKE_BINARY_DIR}/godot-cpp-build" EXCLUDE_FROM_ALL)
    target_link_libraries(subway_core PRIVATE godot::cpp)
else()
    message(FATAL_ERROR "Set GODOT_CPP_DIR (and optionally GODOT_CPP_PREBUILT_LIB)")
endif()

target_include_directories(subway_core PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/src"
    "${EFFEKSEER_INCLUDE_DIR}"
)

target_link_libraries(subway_core PRIVATE
    Jolt::Jolt
    "${EFFEKSEER_LIBRARY}"
    RecastNavigation::Recast
    RecastNavigation::Detour
    RecastNavigation::DetourCrowd
    RecastNavigation::DetourTileCache
    Threads::Threads
)

# Symbol isolation so our bundled JoltPhysics/Effekseer/Recast static libs never clash with Godot Engine internals
if(UNIX AND NOT APPLE)
    target_compile_options(subway_core PRIVATE -fvisibility=hidden -fno-exceptions)
    target_link_options(subway_core PRIVATE -Wl,--exclude-libs,ALL)
elseif(MSVC)
    target_compile_options(subway_core PRIVATE /bigobj /wd4577)
    target_compile_definitions(subway_core PRIVATE NOMINMAX _HAS_EXCEPTIONS=0)
endif()

# Output filename matching addons/subway_core/subway_core.gdextension
set(LIB_BASENAME "libsubway_core.${SUBWAY_TARGET_PLATFORM}.${SUBWAY_TARGET_BUILD}.${SUBWAY_TARGET_ARCH}")
set_target_properties(subway_core PROPERTIES
    PREFIX ""
    OUTPUT_NAME "${LIB_BASENAME}"
    LIBRARY_OUTPUT_DIRECTORY "${SUBWAY_OUTPUT_DIR}"
    RUNTIME_OUTPUT_DIRECTORY "${SUBWAY_OUTPUT_DIR}"
    LIBRARY_OUTPUT_DIRECTORY_RELEASE "${SUBWAY_OUTPUT_DIR}"
    RUNTIME_OUTPUT_DIRECTORY_RELEASE "${SUBWAY_OUTPUT_DIR}"
    LIBRARY_OUTPUT_DIRECTORY_DEBUG "${SUBWAY_OUTPUT_DIR}"
    RUNTIME_OUTPUT_DIRECTORY_DEBUG "${SUBWAY_OUTPUT_DIR}"
)
