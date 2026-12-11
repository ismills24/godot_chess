// The "has a power" mark on fog of war's empowered unknown piece, drawn by the piece shaders
// themselves (wood_hd.gdshader and styles/common.gdshaderinc include this) so it adds no
// material and no shader to a scene. Its geometry is merged into meshes/unknown_empowered.res
// (bake_wood_hd.gd) and flagged by vertex colour alpha 0; every other piece vertex has alpha 1
// (and a mesh without colours reads 1), so nothing else changes. Red carries the place across
// the mark's band, for the runes. One violet for every power: it says the piece has one, not which.
// Set in vertex() (a varying can't be assigned in a function): power_mark = 1.0 - COLOR.a;
varying float power_mark;

// Rune-like strokes along a band: `u` runs along it (one glyph per unit), `v` across (0..1).
// Each glyph is a stem, a bar or a slant picked by a hash, so the band reads as writing.
float power_rune(float u, float v) {
    float cell = floor(u);
    float x = fract(u);
    float h = fract(sin(cell * 91.7) * 43758.5);
    float h2 = fract(sin(cell * 37.3 + 5.1) * 24634.6);
    float stem = 1.0 - smoothstep(0.05, 0.11, abs(x - (0.3 + 0.4 * h)));
    float bar = (1.0 - smoothstep(0.06, 0.13, abs(v - (0.25 + 0.5 * h2)))) * step(0.2, x) * step(x, 0.8);
    float slant = 1.0 - smoothstep(0.05, 0.11, abs((x - 0.5) - (v - 0.5) * (h > 0.5 ? 0.8 : -0.8)));
    float glyph = max(stem, max(bar * step(0.35, h2), slant * step(0.6, h)));
    return glyph * step(0.12, x) * step(x, 0.88);
}

// A sick piece (one carrying a disease, e.g. Rot from an Infected piece's gas): the finish goes
// sallow and blotched with green rot that glows faintly and slowly, so it reads in a dark scene.
// `sickness` is set on the sick pieces' own material (wood_hd_piece.gd's `sick`), so it costs a
// material only while a piece is sick, and no shader. Sines, no noise: it costs next to nothing.
uniform float sickness : hint_range(0.0, 1.0) = 0.0;

void sick_fragment(vec3 local, inout vec3 albedo, inout vec3 emission, inout float roughness) {
    if (sickness <= 0.0) {
        return;
    }
    const vec3 ROT = vec3(0.30, 0.52, 0.10);
    const vec3 GLOW = vec3(0.42, 0.85, 0.16);
    vec3 p = local * 7.0;
    float blot = sin(p.x * 1.3 + sin(p.y * 1.7 + p.z) * 1.6) * sin(p.z * 1.1 + sin(p.x * 1.9 - p.y) * 1.4)
        + 0.5 * sin(p.y * 2.3 + p.x * 0.7);
    float rot_patch = smoothstep(0.05, 0.55, blot);
    vec3 sallow = mix(albedo, albedo * vec3(0.8, 0.95, 0.6) + vec3(0.02, 0.05, 0.0), 0.6);
    albedo = mix(albedo, mix(sallow, ROT * (0.55 + 0.6 * dot(albedo, vec3(0.33))), rot_patch * 0.75), sickness);
    float breathe = 0.75 + 0.25 * sin(TIME * 1.6 + local.y * 6.0);
    emission += GLOW * (0.03 + rot_patch * 0.11) * breathe * sickness;
    roughness = mix(roughness, 0.85, rot_patch * sickness);
}

// Call from fragment() before the selection tint: on the mark, replaces the finish with a
// glow (`local` is the module's local position, `across` the vertex colour's red). The
// circlet is a glowing band with brighter runes round its outer face; the ground ring has
// bright rims and runes between them. It breathes a little on TIME (nothing is processed).
void power_mark_fragment(vec3 local, float across, inout vec3 albedo, inout vec3 emission,
        inout float roughness) {
    sick_fragment(local, albedo, emission, roughness);
    if (power_mark < 0.5) {
        return;
    }
    const vec3 GLOW = vec3(0.72, 0.42, 1.0);
    const vec3 BRIGHT = vec3(1.0, 0.88, 1.0);
    float breathe = 0.88 + 0.12 * sin(TIME * 2.1);
    float around = atan(local.z, local.x) / 6.28318 + 0.5;
    float light;
    float white;
    if (local.y < 0.1) {
        float rim = 1.0 - smoothstep(0.08, 0.2, min(across, 1.0 - across));
        float v = clamp((across - 0.22) / 0.56, 0.0, 1.0);
        float glyph = power_rune(around * 24.0, v) * step(0.22, across) * step(across, 0.78);
        light = 0.6 + max(rim, glyph) * 0.8;
        white = max(rim * 0.35, glyph * 0.8);
    } else {
        float v = clamp((across - 0.25) / 0.5, 0.0, 1.0);
        float glyph = power_rune(around * 18.0, v) * step(0.25, across) * step(across, 0.75);
        light = 0.75 + glyph * 0.6;
        white = 0.2 + glyph * 0.7;
    }
    albedo = GLOW * 0.08;
    emission = mix(GLOW, BRIGHT, white) * light * 1.6 * breathe;
    roughness = 1.0;
}
