shader_type spatial;
// A piece's shadow on the board: a flat quad under the piece (piece-local units, the foot's
// centre at the origin) that darkens what is beneath it. Each of up to two lights throws
// the piece's silhouette away from it, as a tapering streak from the foot: `cast_a` and
// `cast_b` are (direction x, direction z, length, darkness), set by wood_hd_piece.gd from
// the lights near the piece. A faint ring round the foot grounds it under any light.
// Drawn as black with alpha (the same as multiplying by 1 - alpha), not blend_mul: under the
// Compatibility renderer a blend_mul quad comes out solid black in a viewport with glow on
// (the inn's stage), which blacked out the whole board under the pieces.
//
// `puff` turns the same soft blend into a puff of gas or smoke instead (common/gas_cloud.gd): a
// camera-facing quad (a QuadMesh in a MultiMesh, size 1) drawn as a soft, lumpy ball, its colour
// and opacity from the instance colour, a seed in INSTANCE_CUSTOM.x. It lives here rather than in
// a shader of its own because every board already has this shader on its pieces' shadows, so a
// gas cloud adds no shader to a scene (docs/PERFORMANCE.md, at most 8).
render_mode blend_mix, unshaded, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float foot = 0.5;
uniform float ground = 0.3;
uniform vec4 cast_a = vec4(0.0);
uniform vec4 cast_b = vec4(0.0);
uniform bool puff = false;
varying vec2 spot;
varying vec4 tint;
varying float seed;

void vertex() {
    if (puff) {
        spot = VERTEX.xy;
        tint = COLOR;
        seed = INSTANCE_CUSTOM.x;
        // Face the camera, keeping the instance's scale.
        float size = length(MODEL_MATRIX[0].xyz);
        MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * size, INV_VIEW_MATRIX[1] * size,
            INV_VIEW_MATRIX[2] * size, MODEL_MATRIX[3]);
    } else {
        spot = VERTEX.xz;
    }
}

float cast(vec4 c, vec2 p) {
    if (c.w <= 0.0) {
        return 0.0;
    }
    vec2 dir = c.xy;
    float t = clamp(dot(p, dir) / max(c.z, 0.001), 0.0, 1.0);
    float off = length(p - dir * t * c.z);
    // The silhouette narrows from the foot to the head, and softens and fades with distance.
    float radius = foot * mix(0.95, 0.5, t);
    float soft = foot * (0.15 + 0.5 * t);
    float shade = 1.0 - smoothstep(radius - soft, radius + soft, off);
    return shade * mix(1.0, 0.45, t) * c.w;
}

void fragment() {
    if (puff) {
        // A ball of gas: a lumpy rim that rolls slowly (TIME and the seed), a soft edge, lit
        // from above and darker underneath so it reads as a volume, thinner toward its rim.
        vec2 p = spot * 2.0;
        float r = length(p);
        float a = atan(p.y, p.x);
        float rim = 0.84 + 0.08 * sin(a * 3.0 + seed * 6.283 + TIME * 0.9)
            + 0.05 * sin(a * 5.0 - seed * 11.0 - TIME * 0.6);
        float body = 1.0 - smoothstep(rim * 0.2, rim, r);
        // Thicker and thinner wisps inside, rolling slowly.
        body *= 0.8 + 0.2 * sin(p.x * 3.1 + seed * 17.0 + TIME * 0.8) * sin(p.y * 2.7 - seed * 9.0);
        float lit = 0.72 + 0.38 * clamp(p.y * 0.7 + 0.35, 0.0, 1.0) - 0.15 * r;
        ALBEDO = tint.rgb * lit;
        ALPHA = clamp(body * tint.a, 0.0, 1.0);
    } else {
        float d = length(spot) / foot;
        float ring = (1.0 - smoothstep(0.85, 1.35, d)) * ground;
        float dark = max(ring, 1.0 - (1.0 - cast(cast_a, spot)) * (1.0 - cast(cast_b, spot)));
        ALBEDO = vec3(0.0);
        ALPHA = clamp(dark, 0.0, 0.85);
    }
}
