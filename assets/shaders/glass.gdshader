shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

void fragment() {
	float edge = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.05;
	SPECULAR = 0.7;
	ALPHA = 0.28 + 0.5 * edge;
}
