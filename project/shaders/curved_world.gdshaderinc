global uniform float u_curve_x;
global uniform float u_curve_y;
global uniform float u_curve_origin_z;

vec3 apply_curved_world(vec3 local_vertex, mat4 model_mat) {
	vec4 world_pos = model_mat * vec4(local_vertex, 1.0);
	float dist = max(0.0, u_curve_origin_z - world_pos.z);
	float d2 = dist * dist;
	world_pos.x += d2 * u_curve_x;
	world_pos.y += d2 * u_curve_y;
	return (inverse(model_mat) * world_pos).xyz;
}
