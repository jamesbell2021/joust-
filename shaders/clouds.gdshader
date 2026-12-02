shader_type spatial;
render_mode unshaded;

// Sea of cloud below the Sky Islands: soft fbm puffs drifting past, the
// "lava" of the outdoor map (fall in and you're gone).
varying vec3 wpos;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0, a = 0.5;
	for (int k = 0; k < 5; k++) { v += a * noise(p); p *= 2.03; a *= 0.5; }
	return v;
}
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 p = wpos.xz * 0.035 + vec2(TIME * 0.02, TIME * 0.008);
	float n = fbm(p) * 0.7 + fbm(p * 3.1 - TIME * 0.03) * 0.3;
	vec3 shade = vec3(0.55, 0.60, 0.82);
	vec3 lit = vec3(1.0, 0.98, 0.97);
	ALBEDO = mix(shade, lit, smoothstep(0.35, 0.75, n));
}
