// The forge yard's floor: the painting itself, seen from the opening seat, fading to lit cobbles
// as the camera goes down to the board.
// Own shader (docs/PERFORMANCE.md section 2): the library has no surface that shows a backdrop
// plate projected through a fixed eye point, and that projection is what makes the floor and the
// painted plate meet without a seam in the opening shot. One texture read for each of the plate,
// the cobbles and their normal map; no noise, no loops.
shader_type spatial;

uniform sampler2D cobbles : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cobbles_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 tint = vec3(0.8, 0.6, 0.48);
uniform float uv_scale = 14.0;
uniform float roughness_value = 0.92;
// The plate's image, and the transform from world space into the plate's local space (its
// 1 x 1 quad, centred, facing +Z), and the eye it was fitted to, in world space.
uniform sampler2D plate : source_color, filter_linear_mipmap;
uniform mat4 plate_from_world;
uniform vec3 seat;
// 1: the floor shows the painting exactly as the plate behind it does; 0: lit cobbles.
uniform float painted : hint_range(0.0, 1.0) = 1.0;

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 ground = texture(cobbles, UV * uv_scale).rgb * tint;
	// Along the ray from the seat through this point, where it meets the plate: what the painting
	// shows in this direction.
	vec3 eye = (plate_from_world * vec4(seat, 1.0)).xyz;
	vec3 here = (plate_from_world * vec4(world_position, 1.0)).xyz;
	vec3 ray = here - eye;
	vec2 on_plate = (eye + ray * (-eye.z / ray.z)).xy;
	vec3 painting = texture(plate, vec2(on_plate.x + 0.5, 0.5 - on_plate.y)).rgb;
	ALBEDO = ground * (1.0 - painted);
	NORMAL_MAP = texture(cobbles_normal, UV * uv_scale).rgb;
	ROUGHNESS = roughness_value;
	SPECULAR = 0.5 * (1.0 - painted);
	EMISSION = painting * painted;
}
