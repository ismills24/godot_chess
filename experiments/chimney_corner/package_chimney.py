"""Blender packaging only: retain texture bake, normalize the foot, preserve source blend."""
from pathlib import Path
import bpy
from mathutils import Vector
ROOT = Path(__file__).resolve().parents[2]
bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete(use_global=False)
bpy.ops.import_scene.gltf(filepath=str(ROOT/'artifacts/asset_harness/chimney_textured/model_00001.glb'))
meshes = [o for o in bpy.context.scene.objects if o.type == 'MESH']
points = [o.matrix_world @ Vector(c) for o in meshes for c in o.bound_box]
low = Vector(tuple(min(p[i] for p in points) for i in range(3)))
high = Vector(tuple(max(p[i] for p in points) for i in range(3)))
offset = Vector(((low.x+high.x)/2, (low.y+high.y)/2, low.z))
for o in meshes:
    o.location -= offset
bpy.ops.wm.save_as_mainfile(filepath=str(ROOT/'artifacts/asset_harness/chimney_textured/chimney.blend'))
bpy.ops.export_scene.gltf(filepath=str(ROOT/'experiments/chimney_corner/chimney.glb'), export_format='GLB')
