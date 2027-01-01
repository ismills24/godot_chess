"""Turn the TRELLIS.2 piece case into the game's piece-case GLB: Base, a hinged Lid, and 10 slot markers.

The army's case (docs/superpowers/specs/2026-12-30-inventory-design.md, Presentation > Case asset).
Source: assets/props/piece_case/reference.png (Codex imagegen, prompt beside it) -> TRELLIS.2 in WSL
(tools/trellis_wsl, 1024_cascade, seed 42, GGUF Q8_0, 2048 texture) -> this script:
  blender -b --factory-startup --python-exit-code 1 -P tools/asset_harness/export_piece_case.py -- \
      artifacts/asset_harness/piece_case/reference_1024_cascade_s42_00001_.glb assets/props/piece_case/piece_case.glb

What it does (the shell measured off the generated mesh, which shows the case open, its lid hinged
along the back edge):
- Finds the base's rim height, its back edge (the hinge line) and its floor.
- Splits the lid off along the hinge plane (every face above the rim or behind the back wall), measures
  how far it is open, swings it shut about the hinge and stretches it to the base's depth (TRELLIS made
  it a little short), so the exported Lid is closed at 0 degrees with its origin on the hinge axis:
  in Godot, rotating Lid about its local X by about -105 degrees opens it.
- Scales it to CASE_WIDTH and stretches it front to back to CASE_DEPTH: deep enough for two rows of
  compartments each as long as a lying king (the pieces lie on their sides, as in a presentation
  case's trays; common/piece_case.gd lays them). Checks a lying king fits under the shut lid.
- Cuts out TRELLIS's tray (it made round cups for standing pieces) and builds a felt one: a floor, the
  walls lined, dividers making a 2x5 grid of compartments. Puts a marker Slot_<col>_<row> at each
  compartment's floor centre. Seen from the player in front of the case (Godot +Z, the side away
  from the hinge): col 0 is the left, row 0 the front row, row 1 the row by the hinge.
- Decimates the shell to TRIANGLE_BUDGET (6K: the case stands beside the board at about half size,
  well under the large-prop budget of docs/PERFORMANCE.md: <= 15K tris, <= 2 materials, <= 1024
  textures); the tray adds about 100. Splits TRELLIS's one material in two sharing the same textures,
  PieceCase (the wood and brass) and PieceCaseFelt (the felt lining, read off the colour map; the tray's
  faces all sample one felt texel), so a scene can draw the felt and the wood in flat colours with a
  shader it already has (common/piece_case.gd). Shrinks its textures to 1024 (colour, its wood darkened
  to walnut) and 512 (metal-roughness), written as WebP: Godot cannot read the JPEGs Blender writes, and
  PNGs would put the GLB well over 1 MB.
Origin: the middle of the case's underside, Godot +Y up, the front (away from the hinge) facing +Z.

Enemy cases (common/piece_case.gd, RogueChess.Runs.EnemyCase): `--enemy --cols=N` cuts the same case N
compartments wide (same compartment size, the walls and the brass corners kept as they are, the shell between
them stretched), at ENEMY_TRIANGLE_BUDGET, with no textures (the game draws it with the player's case's
materials: same UVs), to piece_case_<N>.glb by default, e.g.
  blender -b --factory-startup --python-exit-code 1 -P tools/asset_harness/export_piece_case.py -- \
      artifacts/asset_harness/piece_case/reference_1024_cascade_s42_00001_.glb assets/props/piece_case/piece_case_8.glb --enemy --cols=8
"""
import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
import numpy
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[2]
WORK = ROOT / "artifacts/asset_harness/piece_case"
ROWS = 2
# Set by args(): the compartments across the case (5: the player's case) and whether to embed the textures.
COLS = 5
TEXTURES = True
# Game units. The pieces lie on their sides in felt compartments, foot to the front (like a
# presentation case's trays). A piece is scaled by (0.44 / 6) / 1.45 on a 6x6 board; the longest
# lying piece is the king, 1.48 (its seat) + 0.968 (its head) = 2.448 piece units, the widest the
# king's foot, 1.1 across.
PIECE_UNIT = (0.44 / 6) / 1.45
LONGEST_PIECE = 2.448 * PIECE_UNIT
WIDEST_PIECE = 1.1 * PIECE_UNIT
HEADROOM = 0.006
# The case's width, its walls (the TRELLIS wood shell's rim band), the felt dividers and the felt floor.
BASE_WIDTH = 0.40
WALL = 0.014
DIVIDER = 0.004
FLOOR = 0.012
# A compartment's width in the 2x5 case, and the band at each end of the case (wall, brass corner) kept rigid
# when a case of another width stretches the shell between them.
COMPARTMENT_WIDTH = (BASE_WIDTH - 2 * WALL - 4 * DIVIDER) / 5
RIGID_END = 0.05
CASE_WIDTH = BASE_WIDTH
# Each compartment: a lying king and a little felt round it.
COMPARTMENT_LENGTH = LONGEST_PIECE + 0.011
CASE_DEPTH = ROWS * COMPARTMENT_LENGTH + (ROWS - 1) * DIVIDER + 2 * WALL
TRIANGLE_BUDGET = 6000
# The enemy's cases (--enemy) are only ever seen beside the board, never up close as the
# player's is on the inventory screen: half the budget.
ENEMY_TRIANGLE_BUDGET = 3000
COLOR_SIZE = 1024
# Multiplier on the wood's colour (sRGB), and a touch less saturation: dark walnut.
WOOD_DARKEN = 0.62
DETAIL_SIZE = 512


def case_width(cols):
    return cols * COMPARTMENT_WIDTH + (cols - 1) * DIVIDER + 2 * WALL


def args():
    global COLS, TEXTURES, CASE_WIDTH, TRIANGLE_BUDGET
    rest = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for flag in rest:
        if flag.startswith("--cols="):
            COLS = int(flag.split("=", 1)[1])
    enemy = "--enemy" in rest
    TEXTURES = not enemy
    if enemy:
        TRIANGLE_BUDGET = ENEMY_TRIANGLE_BUDGET
    CASE_WIDTH = case_width(COLS)
    rest = [a for a in rest if not a.startswith("--")]
    source = Path(rest[0]) if rest else WORK / "reference_1024_cascade_s42_00001_.glb"
    default = f"piece_case_{COLS}.glb" if enemy else "piece_case.glb"
    output = Path(rest[1]) if len(rest) > 1 else ROOT / "assets/props/piece_case" / default
    return source.resolve(), output.resolve()


def widen(obj):
    """From BASE_WIDTH to CASE_WIDTH across (x): the RIGID_END band at each end moves out as it is, the rest stretches."""
    if CASE_WIDTH == BASE_WIDTH:
        return
    half, new_half = BASE_WIDTH / 2, CASE_WIDTH / 2
    inner = half - RIGID_END
    stretch = (new_half - RIGID_END) / inner
    for v in obj.data.vertices:
        x = v.co.x
        if abs(x) > inner:
            v.co.x = math.copysign(abs(x) + new_half - half, x)
        else:
            v.co.x = x * stretch
    obj.data.update()


def triangles(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def load(source):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(source))
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    for o in list(bpy.context.scene.objects):
        if o is not obj:
            bpy.data.objects.remove(o)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return obj


def measure(obj):
    """Rim height, the hinge line (back edge of the base at the rim), the felt floor and the open angle."""
    co = [v.co.copy() for v in obj.data.vertices]
    x_lo, x_hi = min(p.x for p in co), max(p.x for p in co)
    bottom = min(p.z for p in co)
    front = min(p.y for p in co)
    # The front half holds nothing of the lid (it leans back from the hinge), so its top is the rim.
    reach = max(p.y for p in co) - front
    rim = max(p.z for p in co if p.y < front + 0.3 * reach)
    back = max(p.y for p in co if p.z < rim - 0.02)
    # The felt floor: the most common height below the tray's top and above the case's floor, inside the walls.
    inner = [p for p in co if x_lo + 0.06 < p.x < x_hi - 0.06 and front + 0.06 < p.y < back - 0.06
             and bottom + 0.02 < p.z < rim - 0.005]
    counts = {}
    for p in inner:
        key = round(p.z, 3)
        counts[key] = counts.get(key, 0) + 1
    levels = sorted(counts.items(), key=lambda kv: -kv[1])
    floor, tray = sorted(level for level, _ in levels[:2])
    # The lid's axis: centroids of its lower and upper thirds (well clear of the hinge and the top edge).
    lid = [p for p in co if p.z > rim + 0.01]
    top = max(p.z for p in lid)
    span = top - rim

    def centre(z0, z1):
        band = [p for p in lid if z0 <= p.z < z1]
        return Vector((0, sum(p.y for p in band) / len(band), sum(p.z for p in band) / len(band)))

    axis = centre(rim + 0.55 * span, rim + 0.85 * span) - centre(rim + 0.15 * span, rim + 0.45 * span)
    # Angle from closed (pointing forward, -Y) to open, measured about the hinge.
    opened = math.atan2(axis.z, -axis.y)
    return {"x": (x_lo, x_hi), "bottom": bottom, "front": front, "back": back, "rim": rim,
            "floor": floor, "tray": tray, "top": top, "open_angle": opened}


def split_lid(obj, m):
    """Separates the faces above the rim or behind the back wall into a Lid object."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    cut = m["rim"] + 0.004
    lid_faces = [f for f in bm.faces if f.calc_center_median().z > cut or f.calc_center_median().y > m["back"] + 0.004]
    for f in bm.faces:
        f.select = False
    for f in lid_faces:
        f.select = True
    bm.to_mesh(obj.data)
    bm.free()
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.separate(type="SELECTED")
    bpy.ops.object.mode_set(mode="OBJECT")
    lid = [o for o in bpy.context.scene.objects if o.type == "MESH" and o is not obj][0]
    obj.name, lid.name = "Base", "Lid"
    return obj, lid


def lid_underside(lid, m):
    """The shut lid's underside as a line z = a + b * y: the low edge of its walls, front to back,
    leaving out the hinge end (the hinge leaves and the lid's back lip hang lower there)."""
    depth = m["back"] - m["front"]
    bins = 10
    ys, zs = [], []
    for i in range(bins):
        y0 = m["front"] + depth * 0.85 * i / bins
        y1 = m["front"] + depth * 0.85 * (i + 1) / bins
        band = sorted(v.co.z for v in lid.data.vertices if y0 <= v.co.y < y1)
        if len(band) > 20:
            ys.append((y0 + y1) / 2)
            zs.append(band[len(band) // 20])
    my, mz = sum(ys) / len(ys), sum(zs) / len(zs)
    slope = sum((y - my) * (z - mz) for y, z in zip(ys, zs)) / sum((y - my) ** 2 for y in ys)
    return mz - slope * my, slope


def close_lid(lid, m):
    """Swings the lid shut about the hinge, stretches it front-to-back to the base's depth (TRELLIS
    made it short), then levels it and sets its underside down on the rim."""
    hinge = Vector((0, m["back"], m["rim"]))
    about_hinge = lambda angle: Matrix.Translation(hinge) @ Matrix.Rotation(angle, 4, "X") @ Matrix.Translation(-hinge)
    lid.data.transform(about_hinge(m["open_angle"]))
    co = [v.co for v in lid.data.vertices]
    reach = m["back"] - min(p.y for p in co)
    stretch = (m["back"] - m["front"]) / reach
    for v in lid.data.vertices:
        v.co.y = m["back"] - (m["back"] - v.co.y) * stretch
    # The measured open angle is a little off: level the underside (twice, the second pass is a check).
    tilt = 0.0
    for _ in range(2):
        _, slope = lid_underside(lid, m)
        lid.data.transform(about_hinge(-math.atan(slope)))
        tilt += -math.atan(slope)
    level, slope = lid_underside(lid, m)
    sit = m["rim"] - level
    lid.data.transform(Matrix.Translation((0, 0, sit)))
    lid.data.update()
    return {"reach_before": reach, "stretch": stretch, "tilt_deg": math.degrees(tilt), "lift": sit,
            "residual_slope": slope}


def lid_ceiling(lid):
    """The shut lid's inside ceiling: the lowest of the vertices well inside its walls (all panel)."""
    co = [v.co for v in lid.data.vertices]
    x_lo, x_hi = min(p.x for p in co), max(p.x for p in co)
    y_lo, y_hi = min(p.y for p in co), max(p.y for p in co)
    inner = sorted(p.z for p in co if x_lo + 0.2 * (x_hi - x_lo) < p.x < x_hi - 0.2 * (x_hi - x_lo)
                   and y_lo + 0.2 * (y_hi - y_lo) < p.y < y_hi - 0.2 * (y_hi - y_lo))
    return inner[len(inner) // 10]


def felt_uv(obj, image, inside, wood=False):
    """A UV on the felt in the colour map: the median felt face (by brightness) among those `inside`; with
    `wood`, the median wood face instead (neither felt nor brass)."""
    width, height = image.size
    pixels = numpy.empty(len(image.pixels), dtype=numpy.float32)
    image.pixels.foreach_get(pixels)
    rgba = pixels.reshape(height, width, 4)
    uv = obj.data.uv_layers.active.data
    found = []
    for poly in obj.data.polygons:
        if not inside(poly.center):
            continue
        u = sum(uv[i].uv[0] for i in poly.loop_indices) / poly.loop_total
        v = sum(uv[i].uv[1] for i in poly.loop_indices) / poly.loop_total
        r, g, b, _ = rgba[min(max(int((v % 1.0) * height), 0), height - 1), min(max(int((u % 1.0) * width), 0), width - 1)]
        brass = r > 0.45 and g > r * 0.72 and b < g * 0.6
        if (not is_felt(r, g, b) and not brass) if wood else is_felt(r, g, b):
            found.append((r + g + b, u, v))
    found.sort()
    _, u, v = found[len(found) // 2]
    return u, v


def hollow(base, rim):
    """Cuts out TRELLIS's tray (its round slot hollows and everything inside the walls)."""
    inner_x, inner_y = CASE_WIDTH / 2 - WALL, CASE_DEPTH / 2 - WALL
    bm = bmesh.new()
    bm.from_mesh(base.data)
    doomed = [f for f in bm.faces if abs(f.calc_center_median().x) < inner_x
              and abs(f.calc_center_median().y) < inner_y and 0.004 < f.calc_center_median().z < rim + 0.004]
    bmesh.ops.delete(bm, geom=doomed, context="FACES")
    bm.to_mesh(base.data)
    bm.free()
    base.data.update()
    return len(doomed)


def build_tray(base, rim, uv, wall_uv=None):
    """The felt tray: a floor, the walls lined, and dividers making COLS x ROWS compartments. Every
    face is on the felt material, its UVs on one felt texel; the linings, ledges and dividers on
    `wall_uv` if given (a wood texel: wooden dividers, so the compartments read under flat light)."""
    wall_uv = wall_uv or uv
    inner_x, inner_y = CASE_WIDTH / 2 - WALL, CASE_DEPTH / 2 - WALL
    top = rim - 0.001
    bm = bmesh.new()
    bm.from_mesh(base.data)
    layer = bm.loops.layers.uv.active

    def quad(a, b, c, d, texel=None):
        face = bm.faces.new([bm.verts.new(p) for p in (a, b, c, d)])
        face.material_index = 1
        for loop in face.loops:
            loop[layer].uv = texel or wall_uv
        return face

    def block(x0, x1, y0, y1, z0, z1):
        """A box's five visible sides (no underside)."""
        quad((x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1))
        quad((x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1))
        quad((x1, y1, z0), (x0, y1, z0), (x0, y1, z1), (x1, y1, z1))
        quad((x0, y1, z0), (x0, y0, z0), (x0, y0, z1), (x0, y1, z1))
        quad((x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (x1, y0, z1))

    # Floor, facing up; the wall linings, facing in.
    quad((-inner_x, -inner_y, FLOOR), (inner_x, -inner_y, FLOOR), (inner_x, inner_y, FLOOR), (-inner_x, inner_y, FLOOR), uv)
    quad((-inner_x, -inner_y, FLOOR), (-inner_x, -inner_y, top), (inner_x, -inner_y, top), (inner_x, -inner_y, FLOOR))
    quad((inner_x, inner_y, FLOOR), (inner_x, inner_y, top), (-inner_x, inner_y, top), (-inner_x, inner_y, FLOOR))
    quad((-inner_x, inner_y, FLOOR), (-inner_x, inner_y, top), (-inner_x, -inner_y, top), (-inner_x, -inner_y, FLOOR))
    quad((inner_x, -inner_y, FLOOR), (inner_x, -inner_y, top), (inner_x, inner_y, top), (inner_x, inner_y, FLOOR))
    # The ledge between the lining and TRELLIS's rim, so no gap shows at the top of the walls.
    block(-inner_x, inner_x, -inner_y - WALL * 0.5, -inner_y, top - 0.001, top)
    block(-inner_x, inner_x, inner_y, inner_y + WALL * 0.5, top - 0.001, top)
    block(-inner_x - WALL * 0.5, -inner_x, -inner_y, inner_y, top - 0.001, top)
    block(inner_x, inner_x + WALL * 0.5, -inner_y, inner_y, top - 0.001, top)
    width = (2 * inner_x - (COLS - 1) * DIVIDER) / COLS
    length = (2 * inner_y - (ROWS - 1) * DIVIDER) / ROWS
    wall_top = rim - 0.005
    for c in range(1, COLS):
        x = -inner_x + c * width + (c - 0.5) * DIVIDER
        block(x - DIVIDER / 2, x + DIVIDER / 2, -inner_y, inner_y, FLOOR, wall_top)
    for r in range(1, ROWS):
        y = -inner_y + r * length + (r - 0.5) * DIVIDER
        block(-inner_x, inner_x, y - DIVIDER / 2, y + DIVIDER / 2, FLOOR, wall_top)
    bm.normal_update()
    bm.to_mesh(base.data)
    bm.free()
    base.data.update()
    centres_x = [-inner_x + width * (c + 0.5) + c * DIVIDER for c in range(COLS)]
    # Row 0 is the front, Blender -Y (Godot +Z).
    centres_y = [-inner_y + length * (r + 0.5) + r * DIVIDER for r in range(ROWS)]
    return centres_x, centres_y, width, length


def decimate(obj, budget):
    before = triangles(obj)
    if before > budget:
        modifier = obj.modifiers.new("Budget", "DECIMATE")
        modifier.ratio = budget / before
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.modifier_apply(modifier=modifier.name)
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.triangulate(bm, faces=list(bm.faces))
    bm.to_mesh(obj.data)
    bm.free()
    # Smooth shading with the box's edges kept sharp: flat faces would split every vertex in the GLB.
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(40))
    return before, triangles(obj)


def darken_wood(image):
    """TRELLIS painted the wood a mid red-brown; take it down to dark walnut, leaving the felt and the brass."""
    pixels = numpy.empty(len(image.pixels), dtype=numpy.float32)
    image.pixels.foreach_get(pixels)
    rgba = pixels.reshape(-1, 4)
    r, g, b = rgba[:, 0], rgba[:, 1], rgba[:, 2]
    felt = g > numpy.maximum(r, b) * 1.08  # as is_felt
    brass = (r > 0.45) & (g > r * 0.72) & (b < g * 0.6)
    wood = ~(felt | brass)
    grey = rgba[wood, :3].mean(axis=1, keepdims=True)
    rgba[wood, :3] = (rgba[wood, :3] * 0.85 + grey * 0.15) * WOOD_DARKEN
    image.pixels.foreach_set(rgba.ravel())
    image.update()


def shrink_textures(obj):
    sizes = {}
    for mat in obj.data.materials:
        for node in mat.node_tree.nodes:
            if node.type != "TEX_IMAGE" or not node.image:
                continue
            image = node.image
            colour = any(link.to_socket.name == "Base Color" for link in node.outputs[0].links)
            size = COLOR_SIZE if colour else DETAIL_SIZE
            image.scale(size, size)
            if colour:
                darken_wood(image)
            image.file_format = "WEBP"
            sizes[image.name] = [size, size]
    return sizes


def is_felt(r, g, b):
    return g > max(r, b) * 1.08


def split_felt(objects, image):
    """Puts every face whose colour (sampled at its UV centre) is the green felt on a second material,
    PieceCaseFelt, a copy of the first with the same textures."""
    width, height = image.size
    pixels = numpy.empty(len(image.pixels), dtype=numpy.float32)
    image.pixels.foreach_get(pixels)
    rgba = pixels.reshape(height, width, 4)
    wood = objects[0].data.materials[0]
    felt = bpy.data.materials.get("PieceCaseFelt") or wood.copy()
    felt.name = "PieceCaseFelt"
    counts = {}
    for obj in objects:
        if len(obj.data.materials) < 2:
            obj.data.materials.append(felt)
        uv = obj.data.uv_layers.active.data
        felted = 0
        for poly in obj.data.polygons:
            u = sum(uv[i].uv[0] for i in poly.loop_indices) / poly.loop_total
            v = sum(uv[i].uv[1] for i in poly.loop_indices) / poly.loop_total
            x = min(max(int((u % 1.0) * width), 0), width - 1)
            y = min(max(int((v % 1.0) * height), 0), height - 1)
            r, g, b, _ = rgba[y, x]
            poly.material_index = 1 if is_felt(r, g, b) else 0
            felted += poly.material_index
        obj.data.update()
        counts[obj.name] = [felted, len(obj.data.polygons)]
    return counts


def colour_image(obj):
    for node in obj.data.materials[0].node_tree.nodes:
        if node.type == "TEX_IMAGE" and node.image and any(
                link.to_socket.name == "Base Color" for link in node.outputs[0].links):
            return node.image
    raise RuntimeError("the case's material has no colour map")


def main():
    source, output = args()
    obj = load(source)
    m = measure(obj)
    print("measured", json.dumps({k: (round(v, 4) if isinstance(v, float) else v) for k, v in m.items()}))
    base, lid = split_lid(obj, m)
    shut = close_lid(lid, m)
    # Into game units: origin under the middle of the case, CASE_WIDTH wide and CASE_DEPTH deep (the
    # height scaled as the width); Blender's -Y (the front) becomes Godot's +Z.
    scale = BASE_WIDTH / (m["x"][1] - m["x"][0])
    stretch = CASE_DEPTH / (m["back"] - m["front"]) / scale
    centre = Vector(((m["x"][0] + m["x"][1]) / 2, (m["front"] + m["back"]) / 2, m["bottom"]))
    place = Matrix.Scale(scale, 4) @ Matrix.Scale(stretch, 4, Vector((0, 1, 0))) @ Matrix.Translation(-centre)
    for o in (base, lid):
        o.data.transform(place)
        widen(o)
    rim = (m["rim"] - m["bottom"]) * scale
    ceiling = lid_ceiling(lid)
    if FLOOR + WIDEST_PIECE + HEADROOM > ceiling:
        raise RuntimeError("a lying king does not fit under the lid: %.4f > %.4f" % (FLOOR + WIDEST_PIECE + HEADROOM, ceiling))
    hinge = place @ Vector((0, m["back"], m["rim"]))
    # The lid's origin on the hinge axis.
    lid.data.transform(Matrix.Translation(-hinge))
    lid.location = hinge
    colour = colour_image(base)
    inner_x, inner_y = CASE_WIDTH / 2 - WALL, CASE_DEPTH / 2 - WALL
    inside = lambda p: abs(p.x) < inner_x and abs(p.y) < inner_y and p.z > FLOOR
    uv = felt_uv(base, colour, inside)
    # The enemy's case stands at the far end of the board, often in flat, dim light where felt walls
    # vanish into the felt floor (the TRELLIS felt is all one shade): its compartment walls and dividers
    # are the case's wood. (The player's case, nearer the camera and its light, reads with felt ones.)
    wall_uv = felt_uv(base, colour, lambda p: True, wood=True) if not TEXTURES else None
    cut = hollow(base, rim)
    tris = {"Base": decimate(base, int(TRIANGLE_BUDGET * 0.72)), "Lid": decimate(lid, int(TRIANGLE_BUDGET * 0.28))}
    if len(base.data.materials) < 2:
        felt = base.data.materials[0].copy()
        felt.name = "PieceCaseFelt"
        base.data.materials.append(felt)
    xs, ys, width, length = build_tray(base, rim, uv, wall_uv)
    textures = shrink_textures(base)
    base.data.materials[0].name = "PieceCase"
    felt_faces = split_felt([base, lid], colour_image(base))
    markers = {}
    for r in range(ROWS):
        for c in range(COLS):
            name = f"Slot_{c}_{r}"
            empty = bpy.data.objects.new(name, None)
            empty.empty_display_type = "PLAIN_AXES"
            empty.empty_display_size = 0.01
            empty.location = Vector((xs[c], ys[r], FLOOR))
            bpy.context.collection.objects.link(empty)
            markers[name] = [round(v, 4) for v in empty.location]
    output.parent.mkdir(parents=True, exist_ok=True)
    WORK.mkdir(parents=True, exist_ok=True)
    stem = output.stem
    bpy.ops.wm.save_as_mainfile(filepath=str(WORK / f"{stem}.blend"))
    bpy.ops.export_scene.gltf(filepath=str(output), export_format="GLB", export_apply=True, export_yup=True,
                              export_image_format="WEBP" if TEXTURES else "NONE", export_cameras=False, export_lights=False)
    size = [(max(v.co[i] for v in base.data.vertices) - min(v.co[i] for v in base.data.vertices)) for i in range(3)]
    report = {
        "source": str(source.relative_to(ROOT)) if source.is_relative_to(ROOT) else str(source),
        "asset": output.relative_to(ROOT).as_posix() if output.is_relative_to(ROOT) else str(output),
        "triangles": {k: v[1] for k, v in tris.items()}, "triangles_total": triangles(base) + triangles(lid),
        "triangles_source": sum(v[0] for v in tris.values()), "materials": [mt.name for mt in base.data.materials],
        "textures": textures, "felt_faces": felt_faces, "bytes": output.stat().st_size, "scale": scale,
        "depth_stretch": stretch, "open_angle_source_deg": math.degrees(m["open_angle"]), "lid": shut,
        "tray_faces_cut": cut, "rim": rim, "lid_ceiling": ceiling, "compartment": [width, length],
        "base_size_blender_xyz": size, "hinge_blender": list(hinge), "markers_blender": markers,
        "units": "metres-ish game units; Godot = (x, z, -y) of Blender",
    }
    (WORK / ("report.json" if stem == "piece_case" else f"report_{stem}.json")).write_text(json.dumps(report, indent=2), encoding="utf-8")
    print("PIECE_CASE", json.dumps(report, indent=2))


main()
