shader_type spatial;
// The board for the wood set's painted maple and walnut: pale maple and mid walnut squares
// under a soft satin varnish, a dark walnut frame with a maple line round the field.
// The squares sit a step off the pieces' own woods so both sides stand out on them.
// Its gilded variant (chess_set.gd BOARD_VARIANTS "gilded_wood", uniforms gilt and wood_tone in
// wood_common) is this shader a shade darker with gold leaf tooled round the frame: no extra shader.
#include "res://assets/boards/styles/common.gdshaderinc"
#include "res://assets/boards/styles/wood_common.gdshaderinc"

void fragment() {
    vec2 q = board_point();
    float rough;
    vec3 albedo = wood_board_albedo(q, board_seed(q), rough);
    // Gilded (the gilded_wood variant): gold leaf tooled round the frame.
    float metallic = 0.0;
    vec3 glow = vec3(0.0);
    float leaf = wood_gilt();
    if (leaf > 0.0) {
        wood_gild(leaf, albedo, rough, metallic, glow);
    }
    ALBEDO = albedo;
    ROUGHNESS = rough;
    METALLIC = metallic;
    EMISSION = glow;
    SPECULAR = 0.45;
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
