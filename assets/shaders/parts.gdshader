shader_type spatial;
#include "parts.gdshaderinc"

// Finishes: 0 matte, 1 gloss, 2 metal, 4 glowing. Glass has its own shader.
void fragment() {
	int finish = int(v_kind.y + 0.5);
	float grain = grain_of(UV, v_kind.x);
	ALBEDO = COLOR.rgb * grain;
	ROUGHNESS = 0.95;
	if (finish == 1) {
		ROUGHNESS = 0.18;
	} else if (finish == 2) {
		ROUGHNESS = 0.32 + 0.12 * speckle(vec2(UV.y * 260.0, 0.0));
		METALLIC = 0.85;
	} else if (finish == 4) {
		EMISSION = COLOR.rgb * 1.8;
	}
}
