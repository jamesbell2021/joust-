shader_type spatial;
render_mode unshaded;

// Quantised "voxel" lava: noise is sampled per world-space cell, so the
// surface reads as glowing cubes rather than a smooth liquid.
uniform float cell = 1.5;

varying vec3 wpos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 c = floor(wpos.xz / cell);
	float n = noise(c * 0.18 + vec2(TIME * 0.12, TIME * 0.07)) * 0.65
			+ noise(c * 0.45 - vec2(TIME * 0.2)) * 0.35;
	n = floor(n * 6.0) / 6.0;
	vec3 col = mix(vec3(0.40, 0.04, 0.0), vec3(1.0, 0.45, 0.05), n);
	col = mix(col, vec3(1.0, 0.9, 0.4), smoothstep(0.7, 1.0, n));
	vec2 f = fract(wpos.xz / cell);
	float edge = clamp(step(f.x, 0.06) + step(f.y, 0.06), 0.0, 1.0);
	ALBEDO = col * (1.0 - 0.25 * edge);
}
