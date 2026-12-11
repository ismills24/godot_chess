// The wood board's look (styles/wood.gdshader), shared with its weathered variants (wood_sewer).
// Include after common.gdshaderinc.

// The gilded variant (chess_set.gd BOARD_VARIANTS "gilded_wood", the town gate's second game):
// how much gold leaf is tooled round the frame (0: the plain board), and the woods' tone (1: as
// they are; under 1 a shade darker, a richer stain).
uniform float gilt : hint_range(0.0, 1.0) = 0.0;
uniform float wood_tone : hint_range(0.5, 1.0) = 1.0;
// How far the frame reaches out past the playing field on each side (chess_set.gd build(): the
// frame is the field plus 0.05).
const float FRAME_MARGIN = 0.025;

// The frame's dark walnut with its maple line, or the field's maple and walnut squares, at board
// point `q` (square units). Writes the varnish's roughness to `rough`.
vec3 wood_board_albedo(vec2 q, float seed, out float rough) {
    vec3 albedo;
    rough = 0.42;
    if (frame) {
        vec3 p = local_position / square_size;
        float fibre = board_fbm(vec3(p.x * 2.0 + p.z * 2.0, p.y * 30.0, p.x * 0.3));
        albedo = vec3(0.16, 0.085, 0.045) * (0.8 + fibre * 0.4);
        // Gilded, the gold takes the maple line's place.
        albedo = mix(albedo, vec3(0.72, 0.56, 0.34), frame_line(0.18, 0.06) * (1.0 - gilt));
        albedo *= 1.0 - frame_side() * 0.25;
    } else {
        // Grain along the files, each square's veneer cut from a different part of the log.
        float grain = board_fbm(vec3(q.x * 9.0, q.y * 0.7, seed * 40.0)) * 0.7
            + piece_noise(vec3(q.x * 60.0, q.y * 2.0, seed * 9.0)) * 0.3;
        float light = board_light(q);
        vec3 maple = vec3(0.80, 0.64, 0.42) * (0.92 + seed * 0.08);
        vec3 walnut = vec3(0.40, 0.24, 0.13) * (0.9 + seed * 0.14);
        albedo = mix(walnut, maple, light) * (0.88 + grain * 0.2);
        rough += grain * 0.08;
    }
    return albedo * wood_tone;
}

// A line `width` wide, `d` away from its middle, sharp to one screen pixel `pixel` at any distance.
float gilt_stroke(float d, float width, float pixel) {
    return 1.0 - smoothstep(width * 0.5 - pixel * 0.5, width * 0.5 + pixel * 0.5, d);
}

// How much gold leaf covers this point of the frame (0..1), times `gilt`: a fine fillet just
// outside the field and another near the frame's outer edge, and between them a running guilloche,
// two waves crossing at every quarter square into a chain of links with a bead in each, the
// chain meeting a ringed rosette in each corner. On the frame's sides, a single bead line.
float wood_gilt() {
    if (gilt <= 0.0 || !frame) {
        return 0.0;
    }
    float margin = FRAME_MARGIN / square_size;
    vec2 c = board_point() - board_size * 0.5;
    // How far out of the field, across each axis, in square units.
    vec2 out_of = abs(c) - board_size * 0.5;
    float d = max(out_of.x, out_of.y);
    // Derivatives before any branch that varies across the frame.
    float pixel = max(fwidth(d), 1e-5);
    float y = local_position.y / square_size;
    float py = max(fwidth(y), 1e-5);
    if (local_normal.y < 0.5) {
        // The side: a thin gilt line along it, a little under the top edge.
        // The frame box is 0.024 tall, centred on its middle: the line sits 0.0045 under its top.
        return gilt * gilt_stroke(abs(y - 0.0075 / square_size), margin * 0.05, py);
    }
    float stroke = margin * 0.042;
    float g = gilt_stroke(abs(d - margin * 0.1), margin * 0.05, pixel);
    g = max(g, gilt_stroke(abs(d - margin * 0.9), stroke, pixel));
    float across = d - margin * 0.5;
    float h = margin * 0.2;
    if (out_of.x > 0.0 && out_of.y > 0.0) {
        // A corner: a ring with a bead in it.
        float r = length(out_of - margin * 0.5);
        g = max(g, gilt_stroke(abs(r - margin * 0.24), stroke, pixel));
        g = max(g, gilt_stroke(r, margin * 0.16, pixel));
    } else {
        // Along a side: the guilloche, two links a square, the waves crossing on the squares' edges.
        float t = out_of.x > out_of.y ? c.y : c.x;
        float w = 4.0 * PI;
        float wave = h * sin(t * w);
        float slope = h * w * cos(t * w);
        float to_wave = min(abs(across - wave), abs(across + wave)) / sqrt(1.0 + slope * slope);
        g = max(g, gilt_stroke(to_wave, stroke, pixel));
        float link = (fract(t * 4.0) - 0.5) * 0.25;
        g = max(g, gilt_stroke(length(vec2(link, across)), margin * 0.12, pixel));
    }
    return g * gilt;
}

// Gold leaf over albedo `albedo`, where wood_gilt() lays it: burnished, a touch uneven where the
// leaf was laid in pieces. Partly metallic, with a soft fake surround (as metal.gdshader) for the
// reflections the scenes lack (no probes), so it reads as gold rather than yellow paint.
void wood_gild(float leaf, inout vec3 albedo, inout float rough, out float metallic, out vec3 glow) {
    vec3 p = local_position / square_size;
    float laid = piece_noise(p * 7.0 + 5.3);
    vec3 gold = mix(vec3(0.6, 0.44, 0.2), vec3(0.84, 0.66, 0.34), laid);
    albedo = mix(albedo, gold, leaf);
    rough = mix(rough, 0.3, leaf);
    metallic = 0.75 * leaf;
    glow = gold * 0.1 * leaf;
}
