shader_type spatial;
// The forge's board: a plate of worked steel. Light squares are bright polished steel, dark
// squares very dark blued steel, each brushed, the brushing turned a quarter in alternate squares
// so the grid shows in the sheen as well as the tone. The frame is darker forged steel, hammered,
// with a polished bevel line round the field.
// The brushing's long highlight is a Kajiya-Kay term along the brush, done in light() (the
// Compatibility renderer has no anisotropy). The squares stay cool and the pieces' woods warm,
// so maple and walnut both stand out on them.
#include "res://assets/boards/styles/common.gdshaderinc"

// The brush direction in view space, and how strongly this spot takes the sheen.
varying vec3 brush_view;
varying float sheen;

float seam_of(vec2 q) {
    return 1.0 - smoothstep(0.0, max(fwidth(q.x), fwidth(q.y)) * 1.2, board_edge(q));
}

void fragment() {
    vec2 q = board_point();
    vec3 albedo;
    float rough;
    vec3 brush = vec3(1.0, 0.0, 0.0);
    float streak;
    // A grey brushed glow that doesn't scale with the albedo, so even the dark steel shows its
    // brushing in the fake surround.
    float polish = 0.0;
    if (frame) {
        vec3 p = local_position / square_size;
        // Hammered: soft blotches of the peen, with a faint grain along the rails.
        float peen = board_fbm(p * 1.7);
        streak = piece_noise(vec3(p.x * 2.0 + p.z * 2.0, p.y * 60.0, 0.0));
        albedo = vec3(0.13, 0.133, 0.14) * (0.7 + peen * 0.6);
        polish = 0.02 * streak;
        float bevel = frame_line(0.14, 0.05);
        albedo = mix(albedo, vec3(0.6, 0.62, 0.66), bevel);
        rough = mix(0.5 - peen * 0.12, 0.22, bevel);
        albedo *= 1.0 - frame_side() * 0.25;
        brush = abs(local_position.x) > abs(local_position.z) ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0);
        sheen = 0.35 + bevel * 0.6;
    } else {
        float light = board_light(q);
        vec2 cell = floor(q);
        bool turned = mod(cell.x + cell.y, 2.0) > 0.5;
        vec2 run = turned ? q.yx : q;
        brush = turned ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0);
        float seed = board_seed(q);
        streak = piece_noise(vec3(run.x * 1.5, run.y * 160.0, seed * 9.0)) * 0.6
            + piece_noise(vec3(run.x * 0.4, run.y * 45.0, seed * 5.0)) * 0.4;
        // Light: bright steel (the yard's ambient light cools it). Dark: blackened steel.
        vec3 bright = vec3(0.58, 0.575, 0.57) * (0.93 + seed * 0.07);
        vec3 dark = vec3(0.12, 0.122, 0.13) * (0.9 + seed * 0.2);
        albedo = mix(dark, bright, light) * (0.88 + streak * 0.24);
        polish = mix(0.035, 0.03, light) * streak * (1.0 - seam_of(q));
        rough = mix(0.34, 0.3, light) + streak * 0.1;
        float seam = seam_of(q);
        albedo *= 1.0 - seam * 0.55;
        sheen = mix(0.55, 1.0, light) * (0.75 + streak * 0.5) * (1.0 - seam);
    }
    brush_view = normalize((VIEW_MATRIX * (MODEL_MATRIX * vec4(brush, 0.0))).xyz);
    vec3 world_normal = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
    float surround = smoothstep(-0.3, 0.9, world_normal.y);
    float edge = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
    ALBEDO = albedo;
    // A soft fake surround for the reflections the scene lacks (no probes), as metal.gdshader.
    EMISSION = albedo * (0.05 + surround * 0.08 + edge * 0.1) + vec3(polish * surround);
    ROUGHNESS = rough;
    METALLIC = 0.45;
    SPECULAR = 0.6;
    // Fog of war (common.gdshaderinc board_vision): the murk over squares out of sight.
    // Goal squares (the town gate's): a warm gold wash, under the fog.
    float goal = board_goal();
    ALBEDO = mix(ALBEDO, goal_color.rgb, goal * goal_color.a);
    EMISSION += goal_color.rgb * goal * 0.12;
    vec4 vision = board_vision();
    ALBEDO = mix(ALBEDO, vision.rgb, vision.a);
    EMISSION *= 1.0 - vision.a;
    SPECULAR *= 1.0 - vision.a;
    // The brushed sheen is drawn in light(): dim it with the rest.
    sheen *= 1.0 - vision.a;
}

void light() {
    float n_dot_l = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
    vec3 lit = LIGHT_COLOR * ATTENUATION;
    DIFFUSE_LIGHT += lit * n_dot_l / PI;
    vec3 h = normalize(LIGHT + VIEW);
    // Kajiya-Kay: the highlight is drawn out across the brushing.
    float t_dot_h = dot(brush_view, h);
    float across = sqrt(max(1.0 - t_dot_h * t_dot_h, 0.0));
    float aniso = pow(across, mix(260.0, 60.0, ROUGHNESS));
    // A tighter isotropic glint for the polish.
    float glint = pow(clamp(dot(NORMAL, h), 0.0, 1.0), 90.0);
    float facing = smoothstep(0.0, 0.25, n_dot_l);
    vec3 tint = mix(vec3(1.0), ALBEDO / max(max(ALBEDO.r, ALBEDO.g), max(ALBEDO.b, 0.05)), 0.35);
    SPECULAR_LIGHT += lit * tint * facing * sheen * (aniso * 0.35 + glint * 0.25);
}
