// Rooftop-only: the baked city's lit windows, all in one merged surface. Each window carries a
// seed and its own opening coordinates in the vertex colour (build_rooftop_set.gd), so one draw
// gives every window a life of its own: gas light swelling faintly, firelight flickering,
// someone crossing in front of the lamp, a room going dark for a while and lighting again.
// Not in the shared library: StandardMaterial can't vary light per window inside one surface,
// and splitting the windows into many surfaces would cost a draw call for each kind.
shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;

uniform sampler2D atlas : source_color, filter_nearest_mipmap;
// Presentation time from rooftop.gd (deterministic captures drive it too).
uniform float elapsed = 0.0;

float hash(float n) { return fract(sin(n * 91.345 + 3.17) * 47453.5453); }
float wobble(float x) {
	float i = floor(x);
	float f = fract(x);
	return mix(hash(i), hash(i + 1.0), f * f * (3.0 - 2.0 * f));
}

void fragment() {
	vec3 base = texture(atlas, UV).rgb;
	float id = floor(COLOR.r * 255.0 + 0.5) + 1.0;
	vec2 local = COLOR.gb;
	// Every window: a slow, faint swell of the gas mantle. Everything here is unhurried: a city
	// at dusk seen from far off, where a change every few seconds somewhere is plenty.
	float light = 0.95 + 0.05 * wobble(elapsed * 0.12 + id * 7.0);
	vec3 tint = vec3(1.0);
	// About a fifth burn firelight: a gentle, uneven waver, a little redder as it dips.
	if (hash(id * 1.31) < 0.2) {
		float f = wobble(elapsed * 0.9 + id * 3.0) * 0.7 + wobble(elapsed * 2.1 + id) * 0.3;
		light *= 0.84 + 0.18 * f;
		tint = mix(vec3(1.0, 0.82, 0.64), vec3(1.0), f);
	}
	// Now and then someone crosses the room between the lamp and the glass.
	float period = 60.0 + 120.0 * hash(id * 2.71);
	float cycle = elapsed / period + hash(id * 3.97);
	float turn = floor(cycle);
	float crossing = fract(cycle) * period / (4.0 + 3.0 * hash(id + turn * 5.3));
	if (crossing < 1.0 && hash(id * 1.7 + turn * 0.37) < 0.4) {
		float from_left = step(0.5, hash(id + turn * 9.1));
		float at = mix(1.35, -0.35, mix(crossing, 1.0 - crossing, from_left));
		float figure = 1.0 - smoothstep(0.10, 0.26, abs(local.x - at));
		figure *= 1.0 - smoothstep(0.78, 0.92, local.y);
		light *= 1.0 - 0.5 * figure;
	}
	// A few rooms go dark for a spell, then the lamp is lit again.
	if (hash(id * 4.43) < 0.06) {
		float spell = fract(elapsed / (150.0 + 150.0 * hash(id * 5.9)) + hash(id * 6.1));
		float on = smoothstep(0.0, 0.004, spell) * (1.0 - smoothstep(0.75, 0.754, spell));
		light *= mix(0.07, 1.0, on);
	}
	ALBEDO = base * tint * light;
}
