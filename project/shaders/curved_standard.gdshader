shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/curved_world.gdshaderinc"

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform bool use_albedo_texture = false;
uniform vec2 uv_scale = vec2(1.0, 1.0);
uniform vec2 uv_offset = vec2(0.0, 0.0);
uniform float roughness_val : hint_range(0.0, 1.0) = 0.72;
uniform float metallic_val : hint_range(0.0, 1.0) = 0.08;
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy : hint_range(0.0, 8.0) = 0.0;
uniform bool use_instance_color = false;

void vertex() {
	VERTEX = apply_curved_world(VERTEX, MODEL_MATRIX);
	UV = UV * uv_scale + uv_offset;
}

void fragment() {
	vec4 base_col = albedo_color;
	if (use_instance_color) {
		base_col *= COLOR;
	}
	if (use_albedo_texture) {
		base_col *= texture(albedo_texture, UV);
	}
	ALBEDO = base_col.rgb;
	ROUGHNESS = roughness_val;
	METALLIC = metallic_val;
	if (emission_energy > 0.001) {
		EMISSION = emission_color.rgb * emission_energy;
	}
}
