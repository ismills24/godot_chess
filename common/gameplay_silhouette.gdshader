shader_type canvas_item;
render_mode unshaded, blend_disabled;
// Project cached mesh silhouettes in a 2D target; no second 3D scene or shadow pass.
uniform vec2 target_size = vec2(1600.0, 900.0);
instance uniform vec4 clip_x;
instance uniform vec4 clip_y;
instance uniform vec4 clip_w;
void vertex() {
	vec4 point = vec4(VERTEX.xy, UV.x, 1.0);
	float w = max(dot(clip_w, point), 0.00001);
	vec2 ndc = vec2(dot(clip_x, point), dot(clip_y, point)) / w;
	VERTEX = (ndc * vec2(0.5, -0.5) + 0.5) * target_size;
}
void fragment() { COLOR = vec4(1.0); }
