shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

#include "res://shaders/curved_world.gdshaderinc"

void vertex() {
	VERTEX = apply_curved_world(VERTEX, MODEL_MATRIX);
}

void fragment() {
	vec2 centered = UV * 2.0 - vec2(1.0);
	float r2 = dot(centered, centered);
	float glow = exp(-r2 * 3.2);
	float alpha = clamp(glow * COLOR.a, 0.0, 1.0);
	ALBEDO = COLOR.rgb * (1.25 + glow * 0.9);
	ALPHA = alpha;
}
