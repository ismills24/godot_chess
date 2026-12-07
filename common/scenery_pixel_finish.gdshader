shader_type canvas_item;
render_mode unshaded;
// PS1-style finish for scenery, with a projected gameplay silhouette kept sharp.
// The pixel grid follows a fixed count of virtual lines (the PS1 drew about 240), so blocks scale
// with the window instead of being a fixed mosaic. Colour is cut to 15 bits (32 levels a channel)
// through a 4x4 ordered dither on that grid, as the console's GPU did. Scenery is point-sampled:
// no averaging inside a block, so edges stay hard.
uniform sampler2D stage_texture : filter_linear, repeat_disable;
uniform sampler2D sharp_mask : filter_linear, repeat_disable;
uniform float virtual_lines = 270.0;
// Gameplay keeps full resolution; this much of the 15-bit dither is laid over it so the board
// shares the scene's colour depth without losing any detail (0 = untouched).
uniform float gameplay_dither = 0.0;
uniform bool enabled = true;
uniform float vignette = 0.42;
uniform vec3 shadow_tint = vec3(0.012, 0.032, 0.040);
uniform vec3 highlight_tint = vec3(1.02, 0.99, 0.95);
float bayer2(vec2 cell) { return 2.0 * cell.x + 3.0 * cell.y - 4.0 * cell.x * cell.y; }
float bayer4(vec2 cell) {
	return (4.0 * bayer2(mod(cell, 2.0)) + bayer2(mod(floor(cell * 0.5), 2.0)) + 0.5) / 16.0 - 0.5;
}
vec3 grade(vec3 light, vec2 at) {
	float luma = dot(light, vec3(0.2126, 0.7152, 0.0722));
	light = mix(light + shadow_tint * (1.0 - smoothstep(0.0, 0.25, luma)), light * highlight_tint,
		smoothstep(0.35, 0.9, luma));
	float edge = smoothstep(0.30, 0.78, length((at - 0.5) * vec2(1.0, 1.25)));
	return light * (1.0 - vignette * edge * edge);
}
vec3 fifteen_bit(vec3 light, float dither) {
	return floor(clamp(light, 0.0, 1.0) * 31.0 + 0.5 + dither) / 31.0;
}
void fragment() {
	vec2 resolution = vec2(textureSize(stage_texture, 0));
	float pixel_size = max(1.0, floor(resolution.y / virtual_lines + 0.5));
	vec2 cell = floor(UV * resolution / pixel_size);
	vec2 sample_at = (cell + 0.5) * pixel_size / resolution;
	vec3 sharp = grade(texture(stage_texture, UV).rgb, UV);
	vec3 light = grade(texture(stage_texture, sample_at).rgb, sample_at);
	vec3 pixel = fifteen_bit(light, bayer4(cell));
	sharp = mix(sharp, fifteen_bit(sharp, bayer4(floor(UV * resolution))), gameplay_dither);
	// Protect the silhouette and any block whose center would sample gameplay into scenery.
	vec2 texel = 1.0 / resolution;
	float keep = max(texture(sharp_mask, UV).r, texture(sharp_mask, sample_at).r);
	// A one-native-pixel guard protects the original 3D MSAA silhouette coverage.
	keep = max(keep, texture(sharp_mask, UV + vec2(texel.x, 0.0)).r);
	keep = max(keep, texture(sharp_mask, UV - vec2(texel.x, 0.0)).r);
	keep = max(keep, texture(sharp_mask, UV + vec2(0.0, texel.y)).r);
	keep = max(keep, texture(sharp_mask, UV - vec2(0.0, texel.y)).r);
	if (!enabled) { keep = 1.0; }
	COLOR = vec4(clamp(mix(pixel, sharp, smoothstep(0.0, 0.25, keep)), 0.0, 1.0), 1.0);
}
