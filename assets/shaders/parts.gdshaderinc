// What built parts look like. UV is the place on the part in metres, along and
// across the grain. UV2 is the kind of grain and the finish.

varying flat vec2 v_kind;

void vertex() {
	v_kind = UV2;
}

float speckle(vec2 at) {
	return fract(sin(dot(floor(at), vec2(12.9898, 78.233))) * 43758.5453);
}

float grain_of(vec2 at, float kind) {
	if (kind < 0.5) {
		return 1.0;
	}
	if (kind < 1.5) {
		// Wood: long uneven lines.
		float line = at.y * 38.0 + sin(at.x * 2.1 + at.y * 9.0) * 1.3;
		float fade = clamp(1.0 - fwidth(line) * 0.7, 0.0, 1.0);
		return 1.0 - 0.13 * fade * (0.5 + 0.5 * sin(line + sin(at.x * 0.7) * 2.0));
	}
	// Stone: small speckles.
	vec2 dots = at * 22.0;
	float fade = clamp(1.0 - max(fwidth(dots.x), fwidth(dots.y)), 0.0, 1.0);
	return 1.0 - 0.16 * fade * speckle(dots);
}
