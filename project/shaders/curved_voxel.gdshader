shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/curved_world.gdshaderinc"

uniform vec4 rock_color : source_color = vec4(0.24, 0.28, 0.36, 1.0);
uniform vec4 crystal_color : source_color = vec4(0.18, 0.82, 0.96, 1.0);
uniform vec4 crack_glow : source_color = vec4(1.0, 0.52, 0.14, 1.0);
uniform float crystal_glow_strength : hint_range(0.0, 4.0) = 0.85;
uniform bool is_destructible_wall = false;

varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX = apply_curved_world(VERTEX, MODEL_MATRIX);
}

void fragment() {
	vec3 col = COLOR.rgb;
	float luma = dot(col, vec3(0.299, 0.587, 0.114));
	// Blend vertex palette color with procedural rock/crystal variation
	float bands = 0.5 + 0.5 * sin(v_world_pos.y * 2.4 + v_world_pos.z * 0.35);
	vec3 base = mix(rock_color.rgb, col, 0.72);
	if (is_destructible_wall) {
		float crack = smoothstep(0.68, 0.96, abs(sin(v_world_pos.x * 5.2 + v_world_pos.y * 4.1) * cos(v_world_pos.y * 6.0 - v_world_pos.x * 3.0)));
		ALBEDO = mix(base, crack_glow.rgb, crack * 0.65);
		EMISSION = crack_glow.rgb * (0.25 + crack * 1.45);
		ROUGHNESS = 0.58;
		METALLIC = 0.15;
	} else {
		float crystal_mask = smoothstep(0.62, 0.92, bands) * step(0.45, luma);
		ALBEDO = mix(base, crystal_color.rgb, crystal_mask * 0.45);
		EMISSION = crystal_color.rgb * crystal_mask * crystal_glow_strength;
		ROUGHNESS = mix(0.84, 0.25, crystal_mask);
		METALLIC = mix(0.06, 0.35, crystal_mask);
	}
}
