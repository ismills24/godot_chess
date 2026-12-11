shader_type spatial;
// The inn's wood board (styles/wood.gdshader, the same maple and walnut at the same detail),
// left out by the sewer for years like the rat-catcher's table (places/sewer/weathered_plank).
// The varnish has worn through in patches to grey, raw wood; damp has left rust-brown stains with
// tide marks; black mould streaks the grain and grime packs the seams between the squares; the
// frame is scuffed, its maple line chipped. The squares keep their light and dark so the game
// still reads at a glance.
#include "res://assets/boards/styles/common.gdshaderinc"
#include "res://assets/boards/styles/wood_common.gdshaderinc"

uniform float wear : hint_range(0.0, 1.0) = 0.8;
uniform vec3 raw_color : source_color = vec3(0.56, 0.54, 0.49);
uniform vec3 stain_color : source_color = vec3(0.34, 0.21, 0.14);
uniform vec3 mildew_color : source_color = vec3(0.05, 0.05, 0.04);

// Two octaves of the board's noise: enough for broad patches, half the cost of board_fbm.
float patches(vec3 p) {
    return piece_noise(p) * 0.67 + piece_noise(p * 2.03 + 11.7) * 0.33;
}

void fragment() {
    vec2 q = board_point();
    float seed = board_seed(q);
    float rough;
    vec3 color = wood_board_albedo(q, seed, rough);
    // On the frame, work in the same square units round its sides.
    vec2 at = frame ? (local_position.xz + vec2(local_position.y * 3.0)) / square_size + board_size * 0.5 : q;

    // Faded and cold: the colour has gone out of the varnish.
    float lum = dot(color, vec3(0.3, 0.59, 0.11));
    color = mix(color, vec3(lum) * vec3(1.02, 0.98, 0.9), 0.4 * wear);
    // Aged maple yellows and greys; everything is a shade darker with damp.
    color *= mix(vec3(1.0), vec3(0.86, 0.82, 0.72), wear * smoothstep(0.3, 0.6, lum));
    color *= 1.0 - 0.1 * wear;
    // The varnish worn through to grey raw wood, in patches stretched along the grain.
    float bare_n = patches(vec3(at.x * 0.9, at.y * 0.35, 4.1));
    float bare = smoothstep(0.5, 0.64, bare_n) * wear;
    color = mix(color, raw_color * (0.75 + 0.5 * lum), bare * 0.55);
    // Rust-brown damp stains, ringed by a darker tide mark.
    float damp_n = piece_noise(vec3(at * 0.5, 9.3));
    float damp = smoothstep(0.52, 0.6, damp_n) * wear;
    float tide = (1.0 - smoothstep(0.0, 0.012, abs(damp_n - 0.52))) * wear;
    color = mix(color, stain_color * (0.7 + 0.6 * lum), damp * 0.45);
    color *= 1.0 - tide * 0.3;
    // Black mould streaking along the grain.
    float streak = piece_noise(vec3(at.x * 30.0, at.y * 1.3, 2.7));
    color *= 1.0 - 0.35 * wear * smoothstep(0.55, 0.8, streak);
    // Grime packed into the seams between the squares.
    if (!frame) {
        float seam = 1.0 - smoothstep(0.0, 0.035, board_edge(q));
        color *= 1.0 - seam * 0.4 * wear * (0.6 + 0.4 * seed);
    }
    // Mildew specks in clusters, thicker toward the frame where the water lingers.
    vec2 from_middle = abs(at - board_size * 0.5) / (board_size * 0.5);
    float rim = smoothstep(0.6, 1.1, max(from_middle.x, from_middle.y));
    float cluster = smoothstep(0.55 - 0.2 * rim, 0.72 - 0.2 * rim, piece_noise(vec3(at * 1.6, 6.6)));
    float speck = cluster > 0.0 ? smoothstep(0.78, 0.9, piece_noise(vec3(at * 38.0, 8.8))) : 0.0;
    color = mix(color, mildew_color, speck * cluster * 0.75 * wear);
    // The frame: scuffed paler on its corners and edges, the maple line chipped away in places.
    if (frame) {
        float chip = smoothstep(0.55, 0.7, piece_noise(vec3(at * 3.0, 3.3)));
        color = mix(color, raw_color * 0.6, chip * 0.5 * wear);
        color *= 1.0 - frame_side() * 0.2 * wear;
    }

    ALBEDO = color;
    // The satin varnish is gone where the wood is bare; stains and damp keep a little sheen.
    ROUGHNESS = clamp(mix(rough, 0.85, bare) + 0.15 * wear - damp * 0.15, 0.0, 1.0);
    SPECULAR = 0.45 - 0.2 * bare;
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
