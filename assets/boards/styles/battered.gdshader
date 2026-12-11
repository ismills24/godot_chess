shader_type spatial;
// The street urchins' board: a scrap of packing-crate lid with the squares daubed on in soot
// and whitewash, long since scuffed and chipped in the gutter. Planks run along the files with
// dark seams between them; the paint has worn through to bare deal at the square corners and
// in patches where hands and pieces drag; grime blotches it and the edges have gone black.
// It goes with the wood pieces: the "black" is a sooty brown-grey and the "white" a dirty
// cream, a step off walnut and maple, so both sides still read on either colour.
// Three noise lookups per pixel (docs/PERFORMANCE.md).
#include "res://assets/boards/styles/common.gdshaderinc"

void fragment() {
    vec2 q = board_point();
    float seed = board_seed(q);
    // Grain along the planks, grime in broad blotches, and the chipped paint's edges.
    float grain = piece_noise(vec3(q.x * 8.0, q.y * 0.55, 1.3));
    float grime = piece_noise(vec3(q * 1.1, 5.1));
    float chips = piece_noise(vec3(q * 9.0, 9.7 + seed));
    vec3 deal = vec3(0.42, 0.33, 0.22) * (0.72 + grain * 0.4);
    vec3 albedo;
    float rough = 0.86;
    if (frame) {
        // The lid's edge, black with handling and wet; a little bare wood on the top face.
        albedo = deal * mix(0.32, 0.55, grime);
        albedo *= 1.0 - frame_side() * 0.3;
        rough = 0.9;
    } else {
        float light = board_light(q);
        vec3 whitewash = vec3(0.64, 0.6, 0.5) * (0.9 + seed * 0.1);
        vec3 soot = vec3(0.2, 0.17, 0.14) * (0.9 + seed * 0.15);
        vec3 paint = mix(soot, whitewash, light);
        // Paint gone at the corners and edges of each square, and in random chips.
        vec2 inside = 0.5 - abs(fract(q) - 0.5);
        float corner = 1.0 - smoothstep(0.04, 0.13 + chips * 0.1, length(inside));
        float worn = max(smoothstep(0.77, 0.82, chips + seed * 0.05), corner * 0.9);
        albedo = mix(paint, deal, worn * 0.85);
        rough = mix(0.74, 0.9, worn);
        // Plank seams, not lined up with the squares.
        float along = q.x / 1.7 + 0.31;
        float to_seam = (0.5 - abs(fract(along) - 0.5)) * 1.7;
        float pixel = max(fwidth(q.x), 1e-4);
        float seam = 1.0 - smoothstep(0.02, 0.02 + pixel * 1.5, to_seam);
        albedo *= 1.0 - seam * 0.7;
        // Grime, darker toward the board's rim where it sits in the wet.
        vec2 from_middle = abs(q - board_size * 0.5) / (board_size * 0.5);
        float rim = smoothstep(0.75, 1.0, max(from_middle.x, from_middle.y));
        albedo *= mix(0.72, 1.0, smoothstep(0.3, 0.62, grime)) * (1.0 - rim * 0.25);
    }
    ALBEDO = albedo;
    ROUGHNESS = rough;
    SPECULAR = 0.3;
    // Fog of war (common.gdshaderinc board_vision): the murk over squares out of sight.
    // Goal squares (the town gate's): a warm gold wash, under the fog.
    float goal = board_goal();
    ALBEDO = mix(ALBEDO, goal_color.rgb, goal * goal_color.a);
    EMISSION += goal_color.rgb * goal * 0.12;
    vec4 vision = board_vision();
    ALBEDO = mix(ALBEDO, vision.rgb, vision.a);
    EMISSION *= 1.0 - vision.a;
    SPECULAR *= 1.0 - vision.a;
}
