shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

// Falling water: streaks scroll down in world space, so any box can be a waterfall.
varying vec3 wpos;
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float col = floor((wpos.x + wpos.z) * 4.0);
	float speed = 5.0 + hash(vec2(col, 1.0)) * 3.0;
	float streak = fract(wpos.y * 0.35 + TIME * speed * 0.35 + hash(vec2(col, 7.0)));
	float s = smoothstep(0.55, 1.0, streak);
	ALBEDO = mix(vec3(0.45, 0.70, 0.95), vec3(0.95, 0.98, 1.0), s);
	ALPHA = 0.55 + 0.35 * s;
}
