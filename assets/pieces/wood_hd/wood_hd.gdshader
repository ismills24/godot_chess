shader_type spatial;
// The wood set's finish (wood_lighting.gdshaderinc) on solid meshes. Wear is baked in the
// vertex colour: red = exposed edge, green = cavity.
// finish 3 and 4 are forged armour over the same carving (an Armored piece): bright
// hammered steel for the light side, blackened iron for the dark side. They live here rather
// than in a style shader so armour adds no shader to a scene.
#include "res://assets/pieces/wood/wood_lighting.gdshaderinc"
#include "res://assets/pieces/wood_hd/power_mark.gdshaderinc"
uniform int finish = 0;
uniform bool felt_pad = false;
uniform float selection_amount : hint_range(0.0, 1.0) = 0.0;
varying vec3 local_position;
varying vec2 wear;
void vertex() {
    local_position = VERTEX;
    wear = COLOR.rg;
    power_mark = 1.0 - COLOR.a;
}

// Forged steel (light) or blackened iron (dark): hammer facets, soot in the recesses, edges
// worn bright. The scenes have no reflection probes, so a soft fake surround (bright above,
// dark below; `up` is the world normal's height) and a rim stand in for reflections, and the metal is only partly metallic so
// lamplight and firelight still land on it.
void armour(bool dark, vec3 view_normal, vec3 view, float up, out vec3 albedo, out vec3 emission,
        out float roughness) {
    float hammer = piece_noise(local_position * 14.0 + 4.7);
    float facet = floor(hammer * 4.0) / 3.0;
    vec3 base = dark ? vec3(0.15, 0.16, 0.185) : vec3(0.52, 0.54, 0.57);
    albedo = base * (0.92 + facet * 0.12);
    albedo *= 1.0 - clamp(wear.y, 0.0, 1.0) * 0.55;
    // Rubbed edges show bare metal: brighter on both sides, so the dark iron keeps its outline.
    vec3 bare = dark ? vec3(0.50, 0.52, 0.56) : vec3(0.86, 0.87, 0.90);
    albedo = mix(albedo, bare, clamp(wear.x * 1.5, 0.0, 1.0) * 0.8);
    float surround = smoothstep(-0.3, 0.9, up);
    float rim = pow(1.0 - clamp(dot(view_normal, view), 0.0, 1.0), 3.0);
    vec3 sheen = dark ? vec3(0.36, 0.40, 0.48) : vec3(0.70, 0.73, 0.78);
    emission = albedo * (0.04 + surround * 0.14) + sheen * rim * 0.3;
    roughness = (dark ? 0.34 : 0.36) + hammer * 0.1;
}

void fragment() {
    vec3 albedo;
    float roughness;
    float metallic;
    float specular;
    vec3 emission = vec3(0.0);
    bool felt = felt_pad && local_position.y < 0.003;
    if (finish >= 3 && !felt) {
        float up = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y;
        armour(finish == 4, NORMAL, VIEW, up, albedo, emission, roughness);
        metallic = 0.8;
        specular = 0.7;
    } else {
        piece_finish(local_position, finish, wear.x, wear.y, felt, albedo, roughness, metallic, specular);
    }
    power_mark_fragment(local_position, wear.x, albedo, emission, roughness);
    ALBEDO = mix(albedo, vec3(0.4, 0.85, 1.0), selection_amount);
    EMISSION = emission + vec3(0.25, 0.6, 0.8) * selection_amount * 0.6 + piece_fill(ALBEDO);
    ALBEDO *= piece_fill_keep();
    ROUGHNESS = roughness;
    METALLIC = metallic;
    SPECULAR = specular;
}
