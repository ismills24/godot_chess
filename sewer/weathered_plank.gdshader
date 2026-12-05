shader_type spatial;
// The sewer's own shader 2 of 2 (docs/PERFORMANCE.md, section 2): the table top fills the play
// view, and the library has no wood shader yet; the board's wood styles are veneer, not planks.
// Weathered softwood planks for the guard's crates, built from object-space position so the
// grain stays sharp at full resolution however close the camera is. Each plank is cut from an
// imaginary log running along local X: growth rings come from the distance to the log's pith
// (offset per plank), warped by noise, with fine fibres, pores, a few knots and grey weathering
// over the warm brown. The rings and fibres are also carved into the normal.
// Waterlogged (rot > 0): the wood has sat out wet for years by the sewer. Rain bleaches it silver-grey
// with black mould streaking along the grain and pale chalky mottling; rust-brown damp stains ringed by
// tide marks, splits, mildew specks, and dark wet ends and edges. Damp reads glossier.
// Damaged (damage > 0): the splits open up, boots and cages have gouged it, and the edges are worn
// round and crumbling; all three are carved into the relief.

uniform vec3 wood_light : source_color = vec3(0.50, 0.42, 0.34);
uniform vec3 wood_dark : source_color = vec3(0.17, 0.14, 0.12);
uniform vec3 weather_color : source_color = vec3(0.58, 0.57, 0.53);
uniform float weathering : hint_range(0.0, 1.0) = 0.7;
uniform float ring_spacing = 0.013;
uniform float bump = 0.85;
uniform float rot : hint_range(0.0, 1.0) = 0.85;
// Splits, gouges and worn-down edges (0 = sound planks).
uniform float damage : hint_range(0.0, 1.0) = 0.8;
uniform vec3 slime_color : source_color = vec3(0.17, 0.22, 0.08);
uniform vec3 pale_color : source_color = vec3(0.66, 0.66, 0.62);
uniform vec3 stain_color : source_color = vec3(0.36, 0.22, 0.16);
uniform vec3 mildew_color : source_color = vec3(0.045, 0.045, 0.035);
// Half the plank's length (x) and width (z) in its own space, for the soaked ends and edges.
uniform vec2 plank_half = vec2(0.3, 0.05);

varying vec3 obj;
varying vec3 obj_normal;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

float fbm(vec3 p) {
	float total = 0.0;
	float amp = 0.5;
	for (int k = 0; k < 4; k++) {
		total += amp * noise(p);
		p = p * 2.03 + vec3(1.7, 9.2, 3.1);
		amp *= 0.5;
	}
	return total;
}

// Wood at p: x = darkness of the grain (0 light, 1 dark), y = relief (height).
vec2 wood(vec3 p, vec3 seed) {
	// The pith of this plank's log sits off below and to the side of the plank.
	vec2 pith = vec2(-0.09 - seed.x * 0.12, (seed.y - 0.5) * 0.3);
	vec3 q = p + seed * 13.0;
	float warp = fbm(vec3(q.x * 1.2, q.y * 6.0, q.z * 6.0)) * 0.035 + noise(vec3(q.x * 0.35, 0.0, seed.z * 7.0)) * 0.02;
	float radius = length(p.yz - pith) + warp;
	// Knots: a couple of dark eyes along the plank that bend the rings round them.
	float knot_x = (seed.z - 0.5) * 0.5;
	vec2 knot_d = vec2((p.x - knot_x) * 0.55, p.z - (seed.x - 0.5) * 0.08);
	float knot = exp(-dot(knot_d, knot_d) / 0.00018);
	radius += knot * 0.02;
	float ring = fract(radius / ring_spacing);
	// Latewood: a thin dark band at the end of each ring, sharp on one side.
	float late = smoothstep(0.62, 0.86, ring) * (1.0 - smoothstep(0.9, 1.0, ring));
	float fibre = noise(vec3(q.x * 9.0, q.y * 380.0, q.z * 380.0));
	float fibre_fine = noise(vec3(q.x * 22.0, q.y * 900.0, q.z * 900.0));
	float pores = smoothstep(0.78, 0.92, noise(vec3(q.x * 60.0, q.y * 520.0, q.z * 520.0)));
	float dark = late * 0.5 + fibre * 0.25 + fibre_fine * 0.12 + pores * 0.35 + knot * 0.9;
	// Weathered wood is worn soft between the latewood, which stands proud.
	float height = late * 0.6 + fibre * 0.35 + fibre_fine * 0.2 - pores * 0.4 - knot * 0.3;
	return vec2(dark, height);
}

void vertex() {
	obj = VERTEX;
	obj_normal = NORMAL;
}

void fragment() {
	vec3 node = NODE_POSITION_WORLD;
	vec3 seed = vec3(hash(node * 3.7), hash(node * 5.3 + 1.0), hash(node * 7.9 + 2.0));
	vec2 w = wood(obj, seed);
	// ---- Damage, carved into the relief as well as the colour.
	// Splits along the grain, opening wider where the wood has dried and swollen too many times.
	float lane = obj.z * 55.0 + noise(vec3(obj.x * 2.0, 0.0, seed.y * 5.0)) * 1.5;
	float split_on = smoothstep(0.5 - 0.1 * damage, 0.64 - 0.1 * damage, noise(vec3(obj.x * 5.0, floor(lane), seed.z * 13.0)));
	float split = split_on * (1.0 - smoothstep(0.02, 0.05 + 0.07 * damage * split_on, abs(fract(lane) - 0.5)));
	float ragged = noise(vec3(obj.x * 60.0, obj.y * 60.0, obj.z * 60.0) + seed * 3.0);
	// Gouges: short dents and nicks, pressed in by boots, cage feet and knives.
	vec2 gouge_uv = obj.xz * vec2(9.0, 22.0) + seed.xy * 17.0;
	vec2 gouge_cell = floor(gouge_uv);
	float gouge_pick = hash(vec3(gouge_cell, seed.z * 5.0));
	vec2 gouge_at = fract(gouge_uv) - 0.5 + (vec2(hash(vec3(gouge_cell, 1.3)), hash(vec3(gouge_cell, 2.7))) - 0.5) * 0.4;
	float gouge = step(1.0 - 0.3 * damage, gouge_pick) * (1.0 - smoothstep(0.08, 0.32, length(gouge_at * vec2(1.0, 2.2)) + ragged * 0.12));
	// The edges and ends worn round and crumbling, broken back further in places.
	vec2 inside = plank_half - abs(obj.xz);
	float wear = 1.0 - smoothstep(0.0, (0.006 + 0.014 * ragged) * (0.4 + damage), min(inside.x * 0.6, inside.y));
	float h = w.y - split * 1.6 * damage - gouge * 1.1 * damage - wear * 0.9 * damage;
	// Relief from the height's screen-space derivatives (a surface gradient), one wood() per pixel.
	vec3 n = normalize(obj_normal);
	vec3 dpdx = dFdx(obj), dpdy = dFdy(obj);
	vec3 r1 = cross(dpdy, n), r2 = cross(n, dpdx);
	float det = dot(dpdx, r1);
	vec3 grad = (dFdx(h) * r1 + dFdy(h) * r2) * sign(det) / max(abs(det), 1e-12);
	vec3 bent = normalize(n - grad * bump * 0.0015);
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(bent, 0.0)).xyz);

	vec3 color = mix(wood_light, wood_dark, clamp(w.x, 0.0, 1.0));
	// Broad blotches of grey weathering and grime, more toward the plank ends.
	float blotch = fbm(vec3(obj.x * 3.0, obj.y * 3.0, obj.z * 9.0) + seed * 20.0);
	float grey = clamp((blotch - 0.45) * 2.2 + weathering - 0.2, 0.0, 1.0) * weathering;
	color = mix(color, weather_color * (0.8 + 0.4 * w.y), grey);
	color *= 0.9 + 0.2 * noise(vec3(obj.x * 1.5, 0.0, obj.z * 4.0) + seed * 9.0);
	// Scratches: thin pale nicks at a slant across the grain, from years of cages and boots.
	for (int k = 0; k < 3; k++) {
		float angle = 0.35 + float(k) * 1.1 + seed.x * 2.0;
		vec2 dir = vec2(cos(angle), sin(angle));
		vec2 uv = obj.xz * 9.0 + seed.yz * 5.0 + float(k) * 3.7;
		float along = dot(uv, dir);
		float across = dot(uv, vec2(-dir.y, dir.x));
		float cell = floor(across * 2.0);
		float line = abs(fract(across * 2.0) - 0.5);
		float present = step(0.72, hash(vec3(cell, float(k), seed.x * 9.0))) * step(0.45, noise(vec3(along * 0.8, cell, float(k))));
		color = mix(color, color * 1.25 + vec3(0.03, 0.025, 0.02), present * (1.0 - smoothstep(0.004, 0.012, line)) * 0.4 * (1.0 - 0.6 * rot));
	}

	// ---- Waterlogged (reference: referencePics/sewer entrance board.webp).
	// Bleached silver-grey: years of rain wash the brown out of the surface.
	float lum = dot(color, vec3(0.3, 0.59, 0.11));
	color = mix(color, vec3(lum) * vec3(1.0, 0.99, 0.95), 0.7 * rot);
	// Black mould streaking along the grain.
	float streak = noise(vec3(obj.x * 3.5, 0.0, obj.z * 85.0) + seed * 7.0) * 0.7 + noise(vec3(obj.x * 14.0, 0.0, obj.z * 260.0)) * 0.3;
	color *= 1.0 - 0.55 * rot * smoothstep(0.5, 0.78, streak);
	// Pale chalky mottling where the surface has dried out.
	// Stretched along the grain and broken up by the fibres, like the bleached faces of the planks.
	float pale = noise(vec3(obj.x * 7.0, obj.y * 7.0, obj.z * 40.0) + seed * 4.0) * 0.6
		+ noise(vec3(obj.x * 30.0, obj.y * 30.0, obj.z * 300.0)) * 0.4;
	color = mix(color, pale_color * (0.85 + 0.3 * clamp(w.y, 0.0, 1.0)), smoothstep(0.42, 0.68, pale) * 0.7 * rot);
	// Rust-brown damp stains where the water sits, each ringed by a darker tide mark.
	float damp_n = fbm(vec3(obj.x * 2.4, obj.y * 2.0, obj.z * 6.0) + seed * 31.0);
	float damp = smoothstep(0.5, 0.6, damp_n);
	float tide = 1.0 - smoothstep(0.0, 0.03, abs(damp_n - 0.5));
	color = mix(color, stain_color * (0.75 + 0.5 * clamp(1.0 - w.x, 0.0, 1.0)), damp * 0.7 * rot);
	color = mix(color, color * 0.7, tide * 0.35 * rot);
	// The damage: dark splits, gouges with grime packed in, and crumbly worn edges.
	color *= 1.0 - split * 0.85;
	color = mix(color, color * vec3(0.45, 0.4, 0.36), gouge * 0.8 * damage);
	color = mix(color, color * vec3(0.55, 0.5, 0.45), wear * 0.7 * damage);
	// The ends and edges soak first and stay dark, with a little slime in the wettest corners.
	float edge = max(1.0 - smoothstep(0.0, 0.08, inside.x), 1.0 - smoothstep(0.0, 0.01, inside.y));
	float creep = 0.0;
	if (edge > 0.0) {
		float slime = noise(obj * 45.0 + seed * 5.0) * 0.65 + noise(obj * 320.0) * 0.35;
		color *= 1.0 - 0.45 * edge * rot;
		creep = edge * smoothstep(0.6, 0.75, slime);
		color = mix(color, slime_color * (0.7 + 0.6 * slime), creep * 0.35 * rot);
	}
	// Black mildew, speckled in clusters.
	float cluster = smoothstep(0.55, 0.72, noise(vec3(obj.x * 9.0, obj.y * 9.0, obj.z * 22.0) + seed * 11.0));
	float speck = cluster > 0.0 ? smoothstep(0.8, 0.9, noise(vec3(obj.x * 420.0, obj.y * 420.0, obj.z * 600.0) + seed * 3.0)) : 0.0;
	color = mix(color, mildew_color, speck * cluster * 0.7 * rot);

	ALBEDO = color;
	// Still damp: the soaked patches and the slime catch a dull sheen.
	ROUGHNESS = mix(0.82 + 0.12 * w.x, 0.5, clamp(damp * 0.6 + creep, 0.0, 1.0) * rot) + 0.1 * wear * damage;
	SPECULAR = 0.3 + 0.15 * damp * rot;
}
