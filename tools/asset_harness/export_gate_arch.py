"""Author the town gate's little board gate (a stone arch with closed iron-barred doors) and export it.

It stands on the board's frame behind the RoyalGoal escape squares (GoalTile "gate") in the town
gate's first game: chess_set.gd places and scales it. Uses the harness's configured Blender,
modelled by hand, with no image-to-3D step:
  $blender = python tools/asset_harness/harness_config.py blender
  & $blender --background --factory-startup --python-exit-code 1 --python tools/asset_harness/export_gate_arch.py

Units are board squares: the opening is 2 squares wide (it spans two goal squares), and Godot
scales the model by the board's square size. Godot axes: x along the board edge, y up, z toward
the board. The origin is the middle of the arch's front foot, the front face at z = 0; the arch
reaches back (-z) over the frame. Two materials (sandstone, iron), no textures: the gatehouse's
red sandstone and the scene's iron in plain colours, so it adds no shader (docs/PERFORMANCE.md).
"""
import json
import math
from pathlib import Path

import bpy
import bmesh
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / "town_gate/props/gate_arch.glb"
WORK = ROOT / "artifacts/asset_harness/gate_arch"

HALF_OPENING = 1.0      # the opening spans two squares
PIER = 0.36             # pier width
OUTER = HALF_OPENING + PIER
DEPTH = 0.34            # front to back, about the frame's width
SPRING = 0.78            # springline height
RISE = 0.46             # segmental arch rise
RADIUS = (HALF_OPENING ** 2 + RISE ** 2) / (2 * RISE)
CENTRE_Y = SPRING + RISE - RADIUS
RING = 0.24             # voussoir depth
WALL_TOP = CENTRE_Y + RADIUS + RING + 0.04
CORNICE = 0.07
MERLON = 0.2
PROUD = 0.025           # dressed stones stand proud of the wall core
GAP = 0.018             # mortar joints between the dressed stones
BAR = 0.034             # iron bar section
GATE_Z = -0.11          # the doors sit back inside the arch


def point(x, y, z):
    """Author in Godot coordinates: x right, y up, z toward the board."""
    return Vector((x, -z, y))


def material(name, color, metallic, roughness):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    rgb = [int(color[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    linear = [v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in rgb]
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (*linear, 1)
    shader.inputs["Metallic"].default_value = metallic
    shader.inputs["Roughness"].default_value = roughness
    return mat


class Builder:
    """Collects quads and triangles per material into one bmesh, so the prop is one mesh."""

    def __init__(self):
        self.mesh = bmesh.new()

    def face(self, points, index):
        verts = [self.mesh.verts.new(point(*p)) for p in points]
        f = self.mesh.faces.new(verts)
        f.material_index = index
        return f

    def prism(self, outline, z_front, z_back, index, front=True, back=False):
        """Extrudes a convex or concave outline (x, y, counter-clockwise seen from the front)."""
        n = len(outline)
        if front:
            self.face([(x, y, z_front) for x, y in outline], index)
        if back:
            self.face([(x, y, z_back) for x, y in reversed(outline)], index)
        for i in range(n):
            (x0, y0), (x1, y1) = outline[i], outline[(i + 1) % n]
            self.face([(x0, y0, z_front), (x0, y0, z_back), (x1, y1, z_back), (x1, y1, z_front)], index)

    def box(self, low, high, index, bevel=0.0, bottom=False):
        """An axis-aligned block, closed but for its foot (unless `bottom`), its front edges chamfered."""
        (x0, y0, z0), (x1, y1, z1) = low, high
        b = bevel
        outline = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
        if b:
            inner = [(x0 + b, y0 + b), (x1 - b, y0 + b), (x1 - b, y1 - b), (x0 + b, y1 - b)]
            self.face([(x, y, z1) for x, y in inner], index)
            for i in range(4):
                (ax, ay), (bx, by) = outline[i], outline[(i + 1) % 4]
                (cx, cy), (dx, dy) = inner[(i + 1) % 4], inner[i]
                self.face([(ax, ay, z1 - b), (bx, by, z1 - b), (cx, cy, z1), (dx, dy, z1)], index)
            self.prism(outline, z1 - b, z0, index, front=False, back=True)
        else:
            self.prism(outline, z1, z0, index, front=True, back=True)
        if bottom:
            self.face([(x, y0, z) for x, z in ((x0, z0), (x1, z0), (x1, z1), (x0, z1))], index)

    def finish(self, name, materials):
        # Every face is wound outward as authored (counter-clockwise seen from outside), so no
        # normal recalculation, which can flip the open-footed blocks.
        bmesh.ops.triangulate(self.mesh, faces=list(self.mesh.faces))
        data = bpy.data.meshes.new(name)
        self.mesh.to_mesh(data)
        self.mesh.free()
        for mat in materials:
            data.materials.append(mat)
        for polygon in data.polygons:
            polygon.use_smooth = False
        obj = bpy.data.objects.new(name, data)
        bpy.context.collection.objects.link(obj)
        return obj


def arc_y(x, radius=RADIUS):
    """The intrados (or a circle of `radius` about the arch centre) at x."""
    return CENTRE_Y + math.sqrt(max(radius * radius - x * x, 0.0))


def build(stone_index=0, iron_index=1):
    b = Builder()
    half_angle = math.asin(HALF_OPENING / RADIUS)
    # The wall core: piers and spandrels in one U-shaped slab, the opening cut as a segmental arch.
    # The slab is drawn as pieces that are each simple to triangulate: two piers and the spandrel band.
    for side in (-1, 1):
        x0, x1 = sorted((side * HALF_OPENING, side * OUTER))
        b.prism([(x0, 0.0), (x1, 0.0), (x1, SPRING), (x0, SPRING)], 0.0, -DEPTH, stone_index, back=True)
    # Spandrels: from the springline up to the wall top, between the intrados and the outer edge.
    steps = 16
    for i in range(steps):
        a0 = -half_angle + 2 * half_angle * i / steps
        a1 = -half_angle + 2 * half_angle * (i + 1) / steps
        xa, xb = RADIUS * math.sin(a0), RADIUS * math.sin(a1)
        ya, yb = CENTRE_Y + RADIUS * math.cos(a0), CENTRE_Y + RADIUS * math.cos(a1)
        b.prism([(xa, ya), (xb, yb), (xb, WALL_TOP), (xa, WALL_TOP)], 0.0, -DEPTH, stone_index, back=True)
    for side in (-1, 1):
        x0, x1 = sorted((side * HALF_OPENING, side * OUTER))
        b.prism([(x0, SPRING), (x1, SPRING), (x1, WALL_TOP), (x0, WALL_TOP)], 0.0, -DEPTH, stone_index, back=True)
    # The soffit (underside of the arch) is the inner faces of the spandrel strips above.
    # Dressed pier stones: alternating long and short courses, standing proud of the core.
    courses = 5
    height = SPRING / courses
    for side in (-1, 1):
        for course in range(courses):
            y0 = course * height + GAP * 0.5
            y1 = (course + 1) * height - GAP * 0.5
            inner = side * (HALF_OPENING - PROUD)
            outer = side * (OUTER + PROUD)
            if course % 2 == 0:
                x0, x1 = sorted((inner, outer))
                b.box((x0, y0, -0.02), (x1, y1, PROUD), stone_index, bevel=0.012)
            else:
                split = side * (HALF_OPENING + PIER * 0.45)
                for xa, xb in ((inner, split), (split, outer)):
                    x0, x1 = sorted((xa, xb))
                    x0 += GAP * 0.5
                    x1 -= GAP * 0.5
                    b.box((x0, y0, -0.02), (x1, y1, PROUD), stone_index, bevel=0.012)
    # Spandrel ashlar: courses from the springline to the cornice, each stopping short of the
    # voussoir ring (its extrados at the course's foot), a little less proud than the ring.
    extrados = RADIUS + RING
    rows = 5
    row = (WALL_TOP - SPRING) / rows
    for side in (-1, 1):
        for r in range(rows):
            y0 = SPRING + r * row + GAP * 0.5
            y1 = SPRING + (r + 1) * row - GAP * 0.5
            reach = extrados * extrados - (y0 - CENTRE_Y) ** 2
            x_in = (math.sqrt(reach) if reach > 0 else 0.0) + GAP
            x_out = OUTER + PROUD
            if x_out - x_in < 0.1:
                continue
            cuts = [x_in, x_out] if x_out - x_in < 0.45 else \
                [x_in, x_in + (x_out - x_in) * (0.42 if r % 2 else 0.58), x_out]
            for xa, xb in zip(cuts, cuts[1:]):
                x0, x1 = sorted((side * (xa + GAP * 0.5), side * (xb - GAP * 0.5)))
                b.box((x0, y0, -0.02), (x1, y1, PROUD * 0.7), stone_index, bevel=0.01)
    # Voussoirs: seven wedges round the arch, the keystone proud and taller.
    count = 7
    for i in range(count):
        a0 = -half_angle + 2 * half_angle * i / count
        a1 = -half_angle + 2 * half_angle * (i + 1) / count
        gap = GAP * 0.5 / RADIUS
        a0 += gap
        a1 -= gap
        key = i == count // 2
        r0 = RADIUS - PROUD
        r1 = RADIUS + RING + (0.07 if key else 0.0)
        lift = PROUD * (1.6 if key else 1.0)
        quad = [(r0 * math.sin(a0), CENTRE_Y + r0 * math.cos(a0)), (r0 * math.sin(a1), CENTRE_Y + r0 * math.cos(a1)),
                (r1 * math.sin(a1), CENTRE_Y + r1 * math.cos(a1)), (r1 * math.sin(a0), CENTRE_Y + r1 * math.cos(a0))]
        b.prism(quad, lift, -0.02, stone_index)
    # The cornice band and the battlement on top.
    b.box((-OUTER - 0.05, WALL_TOP, -DEPTH - 0.02), (OUTER + 0.05, WALL_TOP + CORNICE, PROUD + 0.03), stone_index,
          bevel=0.015, bottom=True)
    top = WALL_TOP + CORNICE
    merlons = 5
    width = 2 * OUTER / (2 * merlons - 1)
    for m in range(merlons):
        x0 = -OUTER + 2 * m * width
        b.box((x0, top, -DEPTH + 0.02), (x0 + width, top + MERLON, PROUD), stone_index, bevel=0.014)
    # A walkway slab behind the merlons, so the top reads solid from the play view.
    b.box((-OUTER, top, -DEPTH), (OUTER, top + 0.03, PROUD - 0.01), stone_index)

    # The closed doors: two leaves of upright iron bars, rails across, meeting at a lock plate.
    z0, z1 = GATE_Z - BAR, GATE_Z
    leaf_bars = 5
    for side in (-1, 1):
        for i in range(leaf_bars + 1):
            # Stiles at the jamb and the meeting edge, bars between.
            t = i / leaf_bars
            x = side * (HALF_OPENING - BAR * 0.5 - 0.02) * (1 - t) + side * (BAR * 0.6) * t
            top_y = arc_y(abs(x) + BAR * 0.5) - 0.01
            stile = i in (0, leaf_bars)
            w = BAR * (0.65 if stile else 0.5)
            b.box((x - w, 0.03, z0), (x + w, top_y, z1), iron_index)
        for rail_y in (0.1, SPRING * 0.62, SPRING + 0.12):
            reach = min(HALF_OPENING - 0.02, math.sqrt(max(RADIUS ** 2 - (rail_y + BAR - CENTRE_Y) ** 2, 0.0)) - 0.01)
            x0, x1 = sorted((side * 0.01, side * reach))
            b.box((x0, rail_y - BAR * 0.55, z0 - 0.004), (x1, rail_y + BAR * 0.55, z1 + 0.012), iron_index)
    # The lock plate across the meeting stiles.
    b.box((-0.09, SPRING * 0.62 - 0.1, z1), (0.09, SPRING * 0.62 + 0.08, z1 + 0.024), iron_index, bevel=0.008)
    stone = bpy.data.materials["Gate sandstone"]
    iron = bpy.data.materials["Gate iron"]
    return b.finish("GateArch", [stone, iron])


def triangles(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    material("Gate sandstone", "a85a40", 0.0, 0.9)
    material("Gate iron", "2a2826", 0.6, 0.5)
    obj = build()
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    WORK.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(WORK / "gate_arch.blend"))
    bpy.ops.export_scene.gltf(filepath=str(OUTPUT), export_format="GLB", export_apply=True, export_yup=True,
                              export_cameras=False, export_lights=False)
    low = [min(v.co[i] for v in obj.data.vertices) for i in range(3)]
    high = [max(v.co[i] for v in obj.data.vertices) for i in range(3)]
    report = {"asset": OUTPUT.relative_to(ROOT).as_posix(), "triangles": triangles(obj),
              "bytes": OUTPUT.stat().st_size, "materials": [m.name for m in obj.data.materials],
              "bounds_blender": [low, high], "units": "board squares"}
    (WORK / "report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report, indent=2))


main()
