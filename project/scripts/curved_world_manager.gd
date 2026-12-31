class_name CurvedWorldManager
extends RefCounted

var curve_x: float = 0.00045
var curve_y: float = -0.0011
var curve_origin_z: float = 0.0

func apply_globals() -> void:
	RenderingServer.global_shader_parameter_set("u_curve_x", curve_x)
	RenderingServer.global_shader_parameter_set("u_curve_y", curve_y)
	RenderingServer.global_shader_parameter_set("u_curve_origin_z", curve_origin_z)

func update(distance: float, is_playing: bool, elapsed: float, is_jetpack: bool = false) -> void:
	if not is_playing:
		curve_x = lerpf(curve_x, 0.00045, 0.06)
		curve_y = lerpf(curve_y, -0.0011, 0.06)
	else:
		var bend_wave: float = (
			sin(distance * 0.0042 + 0.4) * 0.00105
			+ sin(distance * 0.0017 + 1.9) * 0.00055
		)
		var target_y: float = -0.00095 if is_jetpack else (-0.00138 + sin(elapsed * 0.25) * 0.00012)
		curve_x = lerpf(curve_x, bend_wave, 0.08)
		curve_y = lerpf(curve_y, target_y, 0.08)
	apply_globals()

func bend_point(world_pos: Vector3) -> Vector3:
	var dist: float = maxf(0.0, curve_origin_z - world_pos.z)
	var d2: float = dist * dist
	return Vector3(
		world_pos.x + d2 * curve_x,
		world_pos.y + d2 * curve_y,
		world_pos.z
	)
