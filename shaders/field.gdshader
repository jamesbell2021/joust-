shader_type spatial;
render_mode unshaded, cull_front, blend_add, depth_draw_never;

// Energy-field wall seen from inside the arena (hence cull_front).
// It is nearly invisible at range and lights up only close to the camera or
// when someone bounces off it, so it never adds noise behind distant riders.
uniform float radius = 40.0;
uniform float flash = 0.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float ang = atan(wpos.z, wpos.x);
	vec2 g = vec2(ang * radius / 2.0, wpos.y / 2.0);
	vec2 f = abs(fract(g) - 0.5);
	float line = smoothstep(0.44, 0.5, max(f.x, f.y));
	float scan = 0.5 + 0.5 * sin(wpos.y * 0.8 - TIME * 2.0);
	float near = smoothstep(24.0, 7.0, distance(wpos, CAMERA_POSITION_WORLD));
	ALBEDO = vec3(0.25, 0.5, 1.0);
	ALPHA = line * (0.16 + 0.10 * scan) * near + line * 0.012 + flash * (0.10 + 0.2 * line);
}
