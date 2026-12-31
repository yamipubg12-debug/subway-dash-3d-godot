#include "register_types.h"

#include <Jolt/Jolt.h>
#include <Jolt/Core/Factory.h>
#include <Jolt/RegisterTypes.h>

#include <gdextension_interface.h>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>

#include "subway_effekseer_vfx.h"
#include "subway_jolt_sim.h"
#include "subway_recast_crowd.h"

#include <atomic>

using namespace godot;

namespace {
std::atomic<bool> g_jolt_global_ready{false};
}

void initialize_subway_core_module(ModuleInitializationLevel p_level) {
	if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE) {
		return;
	}

	if (!g_jolt_global_ready.exchange(true)) {
		JPH::RegisterDefaultAllocator();
		JPH::Factory::sInstance = new JPH::Factory();
		JPH::RegisterTypes();
	}

	GDREGISTER_CLASS(SubwayJoltSim);
	GDREGISTER_CLASS(SubwayEffekseerVFX);
	GDREGISTER_CLASS(SubwayRecastCrowd);
}

void uninitialize_subway_core_module(ModuleInitializationLevel p_level) {
	if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE) {
		return;
	}

	if (g_jolt_global_ready.exchange(false)) {
		JPH::UnregisterTypes();
		delete JPH::Factory::sInstance;
		JPH::Factory::sInstance = nullptr;
	}
}

extern "C" {
GDExtensionBool GDE_EXPORT subway_core_library_init(
		GDExtensionInterfaceGetProcAddress p_get_proc_address,
		const GDExtensionClassLibraryPtr p_library,
		GDExtensionInitialization *r_initialization) {
	godot::GDExtensionBinding::InitObject init_obj(p_get_proc_address, p_library, r_initialization);

	init_obj.register_initializer(initialize_subway_core_module);
	init_obj.register_terminator(uninitialize_subway_core_module);
	init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);

	return init_obj.init();
}
}
