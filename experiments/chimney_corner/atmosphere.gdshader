// Rooftop-only atmosphere: shared menu mist has no fixed stack anchor or directional advection.
// Reuses the menu noise library and fog behavior; one shader serves every unlit, unfogged
// camera-facing card of the backdrop: fog banks, exhaust, glows, the lantern flame and the
// painted sky plate (folded in here so the scene stays within its shader budget).
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

#include "res://menu/alley_noise.gdshaderinc"

uniform float elapsed = 0.0;
uniform float phase = 0.0;
uniform float opacity = 0.37;
// Board inspection fades effect sheets instead of overlaying them (see board_inspect.gd).
uniform float fade = 1.0;
uniform bool smoke = false;
// Opt-in chimney plume: bottom anchor stays fixed while billows travel upward/downwind.
// Existing menu fog and smoke retain their original behavior.
uniform bool anchored_plume = false;
uniform bool halo = false;
// Flicker drive from rooftop.gd (1 = steady flame); scales flame height and glow strength.
uniform float intensity = 1.0;
// The lantern flame: a teardrop that leans and wavers. Lean is in card widths at the tip.
uniform bool flame = false;
uniform float lean = 0.0;
// The painted sky and skyline: opaque, sampled point-wise like the rest of the scenery.
uniform bool plate = false;
uniform sampler2D plate_texture : source_color, filter_nearest_mipmap, repeat_disable;
uniform vec4 plate_uv = vec4(1.0, 0.9, 0.0, 0.20);
uniform vec4 mist_color : source_color = vec4(0.23, 0.42, 0.44, 1.0);

void fragment() {
	vec2 p = UV;
	vec2 flow = vec2(p.x * 7.0 + phase - elapsed * 0.19, p.y * 4.5 + elapsed * 0.035);
	float pockets = alley_noise(flow) * 0.74 + alley_noise(flow * 2.32 + 7.3) * 0.26;
	float bank = (p.y - 0.58 + 0.32 * (pockets - 0.5)) * 3.5;
	float edges = smoothstep(0.0, 0.28, p.x) * smoothstep(0.0, 0.28, 1.0 - p.x);
	edges *= smoothstep(0.0, 0.22, p.y) * smoothstep(0.0, 0.26, 1.0 - p.y);
	float amount = edges * exp(-bank * bank) * smoothstep(0.18, 0.80, pockets);
	vec3 shade = mist_color.rgb;
	if (halo) {
		float radius = length(p - 0.5);
		amount = 1.0 - smoothstep(0.04, 0.49, radius);
		amount *= amount;
	}
	if (smoke) {
		float height = 1.0 - p.y;
		float billow = alley_noise(anchored_plume
			? vec2(p.x * 8.0 - elapsed * 0.13 + phase, height * 9.0 - elapsed * 0.32)
			: vec2(p.x * 6.0, p.y * 7.0 + elapsed * 0.58));
		float center = 0.34 + height * (0.16 + 0.22 * sin(height * 3.4 + elapsed * 0.70));
		float width = 0.07 + height * 0.31;
		float profile = abs(p.x - center + (billow - 0.5) * 0.19) / width;
		amount = edges * (1.0 - smoothstep(0.26, 1.0, profile)) * (0.39 + billow * 0.61);
		shade = mix(shade, vec3(0.38, 0.26, 0.19), exp(-height * 5.0) * 0.69);
		if (anchored_plume) {
			float rise = clamp((0.98 - p.y) / 0.98, 0.0, 1.0);
			float advect = billow;
			float axis = 0.15 + rise * 0.64 + sin(rise * 8.0 - elapsed * 0.23 + phase) * rise * 0.045;
			float spread = 0.018 + pow(rise, 0.75) * 0.23;
			spread *= 0.65 + advect * 0.75;
			float distance = abs(p.x - axis + (advect - 0.5) * rise * 0.15) / spread;
			amount = (1.0 - smoothstep(0.35, 1.0, distance)) * (0.55 + 0.45 * advect);
			amount *= smoothstep(0.0, 0.018, rise) * (1.0 - smoothstep(0.72, 1.0, rise));
			shade = mist_color.rgb;
		}
	}
	if (flame) {
		float rise = (0.92 - p.y) / 0.92;
		float waver = alley_noise(vec2(elapsed * 1.1 + phase, rise * 2.2 - elapsed * 1.8)) - 0.5;
		float x = p.x - 0.5 - lean * rise * rise - waver * 0.10 * rise;
		float t = rise / (0.80 * intensity);
		// Widest a third of the way up, closing to a point at the tip, rounded at the wick.
		float half_width = 0.60 * sqrt(max(t, 0.0)) * max(1.0 - t, 0.0);
		float body = 1.0 - smoothstep(0.55, 1.0, abs(x) / max(half_width, 0.001));
		body *= step(0.0, t);
		float core = body * (1.0 - smoothstep(0.15, 0.70, t)) * (1.0 - smoothstep(0.3, 0.8, abs(x) / max(half_width, 0.001)));
		vec3 edge = mix(vec3(1.0, 0.36, 0.08), vec3(1.0, 0.58, 0.18), body);
		shade = mix(edge, vec3(1.0, 0.94, 0.72), core);
		// A blue root at the wick, and a faint glow around the whole flame.
		shade = mix(shade, vec3(0.35, 0.45, 1.0), (1.0 - smoothstep(0.0, 0.12, t)) * 0.55);
		float glow = exp(-dot(vec2(x, (rise - 0.28) * 0.6), vec2(x, (rise - 0.28) * 0.6)) * 30.0) * 0.30;
		amount = clamp(body + glow, 0.0, 1.0);
	}
	if (plate) {
		ALBEDO = texture(plate_texture, p * plate_uv.xy + plate_uv.zw).rgb;
		ALPHA = 1.0;
	} else {
		ALBEDO = shade;
		ALPHA = amount * opacity * fade * (flame ? 1.0 : intensity);
	}
}

