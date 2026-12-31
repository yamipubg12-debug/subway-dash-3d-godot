shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

#include "res://shaders/curved_world.gdshaderinc"

uniform vec4 tint_color : source_color = vec4(0.0, 0.0, 0.0, 0.42);
uniform bool radial_soft_shadow = true;

void vertex() {
	VERTEX = apply_curved_world(VERTEX, MODEL_MATRIX);
}

void fragment() {
	float a = tint_color.a;
	if (radial_soft_shadow) {
		vec2 p = UV * 2.0 - vec2(1.0);
		float r2 = dot(p, p);
		a *= smoothstep(1.0, 0.12, r2);
	}
	ALBEDO = tint_color.rgb;
	ALPHA = a;
}
