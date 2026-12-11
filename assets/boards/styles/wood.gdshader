shader_type spatial;
// The board for the wood set's painted maple and walnut: pale maple and mid walnut squares
// under a soft satin varnish, a dark walnut frame with a maple line round the field.
// The squares sit a step off the pieces' own woods so both sides stand out on them.
#include "res://assets/boards/styles/common.gdshaderinc"
#include "res://assets/boards/styles/wood_common.gdshaderinc"

void fragment() {
    vec2 q = board_point();
    float rough;
    ALBEDO = wood_board_albedo(q, board_seed(q), rough);
    ROUGHNESS = rough;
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
