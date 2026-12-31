"""Turn the TRELLIS.2 piece case into the game's piece-case GLB: Base, a hinged Lid, and 10 slot markers.

The army's case (docs/superpowers/specs/2026-12-30-inventory-design.md, Presentation > Case asset).
Source: assets/props/piece_case/reference.png (Codex imagegen, prompt beside it) -> TRELLIS.2 in WSL
(tools/trellis_wsl, 1024_cascade, seed 42, GGUF Q8_0, 2048 texture) -> this script:
  blender -b --factory-startup --python-exit-code 1 -P tools/asset_harness/export_piece_case.py -- \
      artifacts/asset_harness/piece_case/reference_1024_cascade_s42_00001_.glb assets/props/piece_case/piece_case.glb

What it does, all measured off the generated mesh (the reference shows the case open, its lid hinged
along the back edge, the felt tray holding a 2x5 grid of round slots):
- Finds the base's rim height, its back edge (the hinge line) and the felt floor of the slots.
- Splits the lid off along the hinge plane (every face above the rim or behind the back wall), measures
  how far it is open, swings it shut about the hinge and stretches it to the base's depth (TRELLIS made
  it a little short), so the exported Lid is closed at 0 degrees with its origin on the hinge axis:
  in Godot, rotating Lid about its local X by about -105 degrees opens it.
- Sinks the slot hollows into deep wells (the case grows taller below the tray), until the king standing
  in one fits under the shut lid.
- Finds the slot hollows (vertices on the felt floor), fits an even 2x5 grid to them and puts a marker
  Slot_<col>_<row> at each slot centre at floor height, where a piece's foot rests. Seen from the
  player in front of the case (Godot +Z, the side away from the hinge): col 0 is the left, row 0 the
  front row (nearest the player), row 1 the row by the hinge.
- Scales to game units: a slot's hollow is HOLE_DIAMETER wide, so it takes the widest HD piece foot at
  the size inn/chess_set.gd stands them on a 6x6 board (square 0.44 / 6, pieces at square / 1.45).
- Decimates to TRIANGLE_BUDGET (6K: the case stands beside the board at about half size, so well under
  the large-prop budget of docs/PERFORMANCE.md: <= 15K tris, <= 2 materials, <= 1024 textures). Splits
  TRELLIS's one material in two sharing the same textures, PieceCase (the wood and brass) and
  PieceCaseFelt (the felt lining, read off the colour map), so a scene can draw the felt and the wood
  in flat colours with a shader it already has (common/piece_case.gd). Shrinks its textures to 1024 (colour, its wood darkened to walnut) and 512
  (metal-roughness), written as WebP: Godot cannot read the JPEGs Blender writes, and PNGs would put
  the GLB well over 1 MB.
Origin: the middle of the case's underside, Godot +Y up, the front (away from the hinge) facing +Z.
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
COLS, ROWS = 5, 2
# The widest HD wood foot is the king's, 1.1 piece units across (meshes/king_base.res); on a 6x6
# board a piece is scaled by (0.44 / 6) / 1.45, so it is 0.056 wide. The hollow leaves felt round it.
HOLE_DIAMETER = 0.064
# The tallest piece is the king, 1.48 (its seat) + 0.968 (its head) = 2.448 piece units, at the same
# scale. The shut lid must clear it standing in its well, with a little air above its cross.
TALLEST_PIECE = 2.448 * (0.44 / 6) / 1.45
HEADROOM = 0.006
TRIANGLE_BUDGET = 6000
COLOR_SIZE = 1024
# Multiplier on the wood's colour (sRGB), and a touch less saturation: dark walnut.
WOOD_DARKEN = 0.62
DETAIL_SIZE = 512


def args():
    rest = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    source = Path(rest[0]) if rest else WORK / "reference_1024_cascade_s42_00001_.glb"
    output = Path(rest[1]) if len(rest) > 1 else ROOT / "assets/props/piece_case/piece_case.glb"
    return source.resolve(), output.resolve()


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


def deepen_slots(base, m, grid, floor):
    """Sinks the slot hollows' floors to `floor` (source units), so the pieces stand low enough for the
    lid to shut over them. TRELLIS cut shallow cups; a real case holds its pieces in deep wells.
    The felt walls of each hollow stretch down from the tray top; the rest of the case below the tray
    top (its outer walls and underside) stretches down by the same depth, so the case grows taller
    and the wells still sit inside it. The rim, the tray top and the lid are left as they were."""
    depth = m["floor"] - floor
    if depth <= 0:
        return {"depth": 0.0}
    tray, bottom = m["tray"], m["bottom"]
    well = (tray - floor) / (tray - m["floor"])
    body = (tray - bottom + depth) / (tray - bottom)
    rx, ry = grid["hole_radius"] * 1.2, grid["hole_radius_y"] * 1.2
    sunk = 0
    for v in base.data.vertices:
        z = v.co.z
        if z >= tray:
            continue
        in_hole = z >= m["floor"] - 0.004 and any(
            ((v.co.x - cx) / rx) ** 2 + ((v.co.y - cy) / ry) ** 2 < 1.0 for cx in grid["x"] for cy in grid["y"])
        v.co.z = tray - (tray - z) * (well if in_hole else body)
        sunk += in_hole
    base.data.update()
    return {"depth": depth, "well_stretch": well, "body_stretch": body, "hole_vertices": sunk}


def slot_grid(base, m):
    """Centres of the 2x5 slots: the felt-floor vertices, clustered and fitted to an even grid."""
    x_lo, x_hi = m["x"]
    floor = [v.co for v in base.data.vertices if abs(v.co.z - m["floor"]) < 0.004
             and x_lo + 0.03 < v.co.x < x_hi - 0.03 and m["front"] + 0.03 < v.co.y < m["back"] - 0.03]
    # k-means from an even grid over the tray.
    width, depth = x_hi - x_lo, m["back"] - m["front"]
    centres = [Vector((x_lo + width * (c + 0.5) / COLS, m["front"] + depth * (r + 0.5) / ROWS, 0))
               for r in range(ROWS) for c in range(COLS)]
    for _ in range(20):
        groups = [[] for _ in centres]
        for p in floor:
            best = min(range(len(centres)), key=lambda i: (p.x - centres[i].x) ** 2 + (p.y - centres[i].y) ** 2)
            groups[best].append(p)
        centres = [Vector((sum(p.x for p in g) / len(g), sum(p.y for p in g) / len(g), 0)) if g else c
                   for g, c in zip(groups, centres)]
    # Each hollow's half-width across (x) and front to back (y), ignoring the odd stray vertex.
    def reach(values):
        values = sorted(abs(v) for v in values)
        return values[int(len(values) * 0.98)]

    rx = sum(reach([p.x - c.x for p in g]) for g, c in zip(groups, centres)) / len(groups)
    ry = sum(reach([p.y - c.y for p in g]) for g, c in zip(groups, centres)) / len(groups)
    # An even grid: one x per column, one y per row, the pitches fitted by least squares.
    xs = [sum(centres[r * COLS + c].x for r in range(ROWS)) / ROWS for c in range(COLS)]
    ys = [sum(centres[r * COLS + c].y for c in range(COLS)) / COLS for r in range(ROWS)]
    mean_c = (COLS - 1) / 2
    pitch_x = sum((c - mean_c) * (x - sum(xs) / COLS) for c, x in enumerate(xs)) / sum((c - mean_c) ** 2 for c in range(COLS))
    x0 = sum(xs) / COLS
    even_x = [x0 + (c - mean_c) * pitch_x for c in range(COLS)]
    return {"x": even_x, "y": ys, "pitch_x": pitch_x, "pitch_y": ys[1] - ys[0],
            "hole_radius": rx, "hole_radius_y": ry, "raw": [tuple(c[:2]) for c in centres],
            "counts": [len(g) for g in groups]}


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
    grid = slot_grid(base, m)
    print("grid", json.dumps(grid))
    if min(grid["counts"]) < 10:
        raise RuntimeError("a slot hollow was not found on the felt floor: %s" % grid["counts"])
    scale = HOLE_DIAMETER / (2 * grid["hole_radius"])
    deep = deepen_slots(base, m, grid, lid_ceiling(lid) - (TALLEST_PIECE + HEADROOM) / scale)
    m["floor"] -= deep["depth"]
    m["bottom"] -= deep["depth"]
    # TRELLIS made the case too deep front to back: its round slots came out as ovals about a third
    # longer than wide. Squash the depth until they are round again (the lid is shut by now, so this
    # only shortens it).
    squash = grid["hole_radius"] / grid["hole_radius_y"]
    # Into game units: origin under the middle of the case, scaled; Blender's -Y (the front) becomes Godot's +Z.
    centre = Vector(((m["x"][0] + m["x"][1]) / 2, (m["front"] + m["back"]) / 2, m["bottom"]))
    place = Matrix.Scale(scale, 4) @ Matrix.Scale(squash, 4, Vector((0, 1, 0))) @ Matrix.Translation(-centre)
    for o in (base, lid):
        o.data.transform(place)
    hinge = place @ Vector((0, m["back"], m["rim"]))
    # The lid's origin on the hinge axis.
    lid.data.transform(Matrix.Translation(-hinge))
    lid.location = hinge
    tris = {"Base": decimate(base, int(TRIANGLE_BUDGET * 0.72)), "Lid": decimate(lid, int(TRIANGLE_BUDGET * 0.28))}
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
            empty.location = place @ Vector((grid["x"][c], grid["y"][r], m["floor"]))
            bpy.context.collection.objects.link(empty)
            markers[name] = [round(v, 4) for v in empty.location]
    output.parent.mkdir(parents=True, exist_ok=True)
    WORK.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(WORK / "piece_case.blend"))
    bpy.ops.export_scene.gltf(filepath=str(output), export_format="GLB", export_apply=True, export_yup=True,
                              export_image_format="WEBP", export_cameras=False, export_lights=False)
    size = [(max(v.co[i] for v in base.data.vertices) - min(v.co[i] for v in base.data.vertices)) for i in range(3)]
    report = {
        "source": str(source.relative_to(ROOT)) if source.is_relative_to(ROOT) else str(source),
        "asset": output.relative_to(ROOT).as_posix() if output.is_relative_to(ROOT) else str(output),
        "triangles": {k: v[1] for k, v in tris.items()}, "triangles_total": sum(v[1] for v in tris.values()),
        "triangles_source": sum(v[0] for v in tris.values()), "materials": [mt.name for mt in base.data.materials],
        "textures": textures, "felt_faces": felt_faces, "bytes": output.stat().st_size, "scale": scale, "depth_squash": squash,
        "open_angle_source_deg": math.degrees(m["open_angle"]), "lid": shut, "slots_deepened": deep,
        "base_size_blender_xyz": size, "hinge_blender": list(hinge),
        "slot_pitch": [grid["pitch_x"] * scale, grid["pitch_y"] * scale * squash],
        "slot_hole_diameter": 2 * grid["hole_radius"] * scale, "markers_blender": markers,
        "units": "metres-ish game units; Godot = (x, z, -y) of Blender",
    }
    (WORK / "report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print("PIECE_CASE", json.dumps(report, indent=2))


main()
