shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

uniform sampler2D height_map : filter_linear, repeat_disable;
uniform sampler2D color_map : source_color, filter_linear, repeat_disable;
uniform float map_size;
uniform float blend_m;
uniform float soil_depth;
uniform float rock_depth;
uniform float snow_line;
uniform float cliff_slope;
uniform vec3 soil_color : source_color;
uniform vec3 rock_color : source_color;
uniform vec3 snow_color : source_color;

// One column per ore vein: middle and radius on top, colour below.
uniform sampler2D ore_map : filter_nearest, repeat_disable;
uniform int ore_count = 0;
uniform float ore_wobble;
uniform float ore_view;

// Set by the terrain add-on. The two functions below are from its manual and
// close the gaps between pieces of ground with different detail.
uniform int u_transition_mask;

varying vec3 world_position;

float get_transvoxel_secondary_factor(int idata) {
	int transition_mask = u_transition_mask & 0xff;
	int cell_border_mask = (idata >> 0) & 63;
	int vertex_border_mask = (idata >> 8) & 63;
	int m = transition_mask & cell_border_mask;
	float t = float(m != 0);
	t *= float((vertex_border_mask & ~transition_mask) == 0);
	return t;
}

vec3 get_transvoxel_position(vec3 vertex_pos, vec4 fdata) {
	int idata = floatBitsToInt(fdata.a);
	float secondary_factor = get_transvoxel_secondary_factor(idata);
	vec3 pos = mix(vertex_pos, fdata.xyz, secondary_factor);
	int itransition = (idata >> 16) & 0xff;
	float transition_cull = float(itransition == 0 || (itransition & u_transition_mask) != 0);
	return pos * transition_cull;
}

void vertex() {
	VERTEX = get_transvoxel_position(VERTEX, CUSTOM0);
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float up = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y;
	// One normal per triangle gives the crisp low-poly look. The slivers that
	// join pieces of ground can face anywhere and would show as dark lines, so
	// they keep the smooth normal.
	vec3 face = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	face = dot(face, VIEW) < 0.0 ? -face : face;
	NORMAL = dot(face, NORMAL) > 0.9 ? face : NORMAL;

	vec2 uv = world_position.xz / map_size + 0.5;
	float side = blend_m / 3.0 / map_size;
	vec3 color = 0.25 * (
		texture(color_map, uv + vec2(side, side)).rgb
		+ texture(color_map, uv + vec2(-side, side)).rgb
		+ texture(color_map, uv + vec2(side, -side)).rgb
		+ texture(color_map, uv + vec2(-side, -side)).rgb
	);
	color = mix(color, snow_color, smoothstep(snow_line - 8.0, snow_line + 8.0, world_position.y));
	color = mix(rock_color, color, smoothstep(cliff_slope - 0.06, cliff_slope + 0.06, up));

	float depth = texture(height_map, uv).r - world_position.y;
	color = mix(color, soil_color, smoothstep(soil_depth * 0.5, soil_depth, depth));
	color = mix(color, rock_color, smoothstep(rock_depth * 0.7, rock_depth, depth));

	// The same shape as WorldGen.is_in_vein, so what you see is what you dig.
	if (length(VERTEX) < ore_view) {
		for (int i = 0; i < ore_count; i++) {
			vec4 vein = texelFetch(ore_map, ivec2(i, 0), 0);
			vec3 offset = world_position - vein.xyz;
			float wobble = sin(offset.x * 1.7) * sin(offset.y * 1.9) * sin(offset.z * 1.5);
			if (length(offset) < vein.w * (1.0 + ore_wobble * wobble)) {
				vec3 ore = texelFetch(ore_map, ivec2(i, 1), 0).rgb;
				// Lumps of ore with a little rock showing between them.
				vec3 lump = sin(world_position * 5.0) * sin(world_position.zxy * 3.3);
				color = mix(rock_color, ore, lump.x + lump.y + lump.z > -0.5 ? 1.0 : 0.35);
				break;
			}
		}
	}
	ALBEDO = color;
	ROUGHNESS = 1.0;
}
