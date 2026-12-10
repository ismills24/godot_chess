"""Decimate the TRELLIS forge props to the docs/PERFORMANCE.md asset budgets.

Run with Blender:
  blender -b --python experiments/forge/reduce_props.py -- <src.glb> <out.glb> <target_tris> <texture_px>

Keeps the generated texture (downscaled, WebP: Godot rejected the JPEGs Blender wrote) and moves the origin to the bottom centre,
so a prop stands on y = 0 in Godot.
"""
import sys
import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
src, out, target, tex = argv[0], argv[1], int(argv[2]), int(argv[3])

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
bpy.ops.object.select_all(action="DESELECT")
for o in meshes:
    o.select_set(True)
bpy.context.view_layer.objects.active = meshes[0]
if len(meshes) > 1:
    bpy.ops.object.join()
obj = bpy.context.view_layer.objects.active
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

before = len(obj.data.polygons)
mod = obj.modifiers.new("decimate", "DECIMATE")
mod.decimate_type = "COLLAPSE"
mod.ratio = min(1.0, target / max(before, 1))
mod.use_collapse_triangulate = True
bpy.ops.object.modifier_apply(modifier=mod.name)
# Smooth normals let faces share vertices (flat export gives every triangle its own three).
bpy.ops.object.shade_smooth()

# Bottom centre at the origin (Blender Z-up; glTF export turns it into Godot's Y-up).
pts = [Vector(c) for c in obj.bound_box]
lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
shift = Vector(((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, lo.z))
for v in obj.data.vertices:
    v.co -= shift

for image in bpy.data.images:
    if image.size[0] > tex:
        image.scale(tex, tex)

bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", export_image_format="WEBP",
                          export_image_quality=88, use_selection=False)
size = hi - lo
print(f"REDUCED {before} -> {len(obj.data.polygons)} tris, size x{size.x:.3f} y{size.y:.3f} z{size.z:.3f}")
