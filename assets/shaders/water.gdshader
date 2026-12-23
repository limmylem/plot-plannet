shader_type spatial;
render_mode cull_disabled;

uniform sampler2D height_map : filter_linear, repeat_disable;
uniform float map_size;
uniform float sea_level;
uniform vec3 water_color : source_color;

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += 0.08 * sin(world_position.x * 0.35 + TIME) * cos(world_position.z * 0.3 + TIME * 0.8);
}

void fragment() {
	// Water only exists where the natural ground is under the sea, so caves and
	// holes dug inland stay dry.
	float ground = texture(height_map, world_position.xz / map_size + 0.5).r;
	if (ground > sea_level + 0.3) {
		discard;
	}
	float depth = sea_level - ground;
	ALBEDO = water_color;
	ALPHA = mix(0.55, 0.92, smoothstep(0.0, 12.0, depth));
	ROUGHNESS = 0.15;
	SPECULAR = 0.4;
}
