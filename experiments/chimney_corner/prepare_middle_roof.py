"""Distance-only derivative of the textured generated roof; near roof stays untouched."""
import bpy, bmesh
from mathutils import Vector
from pathlib import Path
root = Path(__file__).resolve().parents[2]
props = root / 'experiments/chimney_corner/props'
bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete(use_global=False)
bpy.ops.import_scene.gltf(filepath=str(props/'left_roof.glb'))
for obj in list(bpy.context.scene.objects):
    if obj.type != 'MESH':
        continue
    bpy.context.view_layer.objects.active = obj
    # Fixed gameplay camera envelope: preserve every front-facing triangle, including
    # thin railing. Only remove rear faces that cannot be seen from the player's seat.
    # Godot local camera (-1.057, 1.667, 3.827), converted to Blender Z-up.
    camera = obj.matrix_world.inverted() @ Vector((-1.057, -3.827, 1.667))
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bm.normal_update()
    hidden = [f for f in bm.faces if f.normal.dot((camera - f.calc_center_median()).normalized()) < -0.05]
    bmesh.ops.delete(bm, geom=hidden, context='FACES_ONLY')
    bm.to_mesh(obj.data)
    bm.free()
    print('Retained faces', len(obj.data.polygons))
bpy.ops.export_scene.gltf(filepath=str(props/'middle_roof.glb'), export_format='GLB')
print('Saved distance-only roof; near roof unchanged')

