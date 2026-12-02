shader_type spatial;

// Riders must pop against the dark cavern from any angle, so on top of
// normal lighting they self-illuminate with a fraction of their own colour.
// `burn` (0..1) chars a dismounted ragdoll that has hit the lava: the voxels
// blacken while hot cracks flicker through them.
uniform float glow = 0.45;
uniform float burn = 0.0;

varying vec3 wpos;

float hash(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 45.164))) * 43758.5453);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 c = pow(COLOR.rgb, vec3(2.2)); // vertex colours are authored in sRGB
	ALBEDO = c;
	ROUGHNESS = 0.9;
	EMISSION = c * glow;
	if (burn > 0.0) {
		float cell = hash(floor(wpos * 10.0));
		float flick = 0.6 + 0.4 * sin(TIME * 18.0 + cell * 40.0);
		float hot = step(1.0 - burn * 0.8, cell) * flick;
		ALBEDO = mix(c, vec3(0.04, 0.025, 0.02), burn);
		EMISSION = mix(c * glow, vec3(0.0), burn) + vec3(1.0, 0.36, 0.05) * hot * 2.2 * burn;
	}
}
