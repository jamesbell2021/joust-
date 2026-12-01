shader_type spatial;

// Riders must pop against the dark cavern from any angle, so on top of
// normal lighting they self-illuminate with a fraction of their own colour.
uniform float glow = 0.45;

void fragment() {
	vec3 c = pow(COLOR.rgb, vec3(2.2)); // vertex colours are authored in sRGB
	ALBEDO = c;
	ROUGHNESS = 0.9;
	EMISSION = c * glow;
}
